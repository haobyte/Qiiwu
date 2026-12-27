"""Skin the two Qiiwu Tripo meshes. Inputs are the uncompressed, UV-preserving
GLB 2.0 exports. Pure data transform: source JPEG, UVs and indices stay intact.
Dependencies: numpy, scipy. Positions and rig landmarks use +Y up, +X forward.
"""
import argparse, hashlib, json, struct
from pathlib import Path
import numpy as np
from scipy.sparse import coo_matrix

def ramp(a,b,x):
    u=np.clip((x-a)/(b-a),0,1)
    return u*u*(3-2*u)

def turn(p,pivot,radians):
    x,y,z=(p-pivot).T
    c,s=np.cos(radians),np.sin(radians)
    return np.stack([x*c+z*s,y,z*c-x*s],axis=1)+pivot

class Rig:
    def __init__(self,file,scale):
        b=file.read_bytes()
        magic,ver,size,n,chunk=struct.unpack_from('<4sIII4s',b)
        assert (magic,ver,size,chunk)==(b'glTF',2,len(b),b'JSON')
        self.doc=j=json.loads(b[20:20+n])
        assert len(j['nodes'])==len(j['meshes'])==1 and j['nodes'][0].get('mesh')==0 and not j.get('skins')
        self.data=bytearray(b[n+28:])
        self.prim=j['meshes'][0]['primitives'][0]
        def array(i,dtype,dim):
            a=j['accessors'][i]; v=j['bufferViews'][a['bufferView']]
            assert not v.get('byteStride') and a['componentType']==(5125 if dtype=='I' else 5126)
            return np.frombuffer(self.data,dtype,a['count']*dim,offset=v.get('byteOffset',0)+a.get('byteOffset',0)).reshape(-1,dim).copy()
        self.p=array(self.prim['attributes']['POSITION'],'f',3)
        self.n=array(self.prim['attributes']['NORMAL'],'f',3)
        self.faces=array(self.prim['indices'],'I',1).reshape(-1,3)
        self.scale=scale
        self.N=len(self.p)
        self.ids={}; self.centers=[];self.parents=[];self.influences=[]
        self.blink=np.zeros_like(self.p)
        self.add('Body',[0,0,0],None)
        tex=j['bufferViews'][j['images'][0]['bufferView']]
        i=tex.get('byteOffset',0)
        self.color=hashlib.sha256(self.data[i:i+tex['byteLength']]).hexdigest()

    def add(self,name,center,parent='Body',weights=None):
        self.ids[name]=len(self.ids)
        self.centers.append(np.array(center)*self.scale)
        self.parents.append(self.ids[parent] if parent else -1)
        self.influences.append(np.zeros(self.N) if weights is None else weights)

    def eyes(self,pivots,radii):
        for pivot in pivots:
            d=self.p-np.array(pivot)
            mask=1-ramp(.76,1.35,np.linalg.norm(d/radii,axis=1))
            self.blink[:,1]-=d[:,1]*.92*mask

    def put(self,arr,kind,typ=5126):
        j=self.doc
        raw=arr.astype('<f4' if typ==5126 else '<u2').tobytes()
        j['bufferViews'].append(dict(buffer=0,byteOffset=len(self.data),byteLength=len(raw)))
        self.data.extend(raw);self.data.extend(bytes(-len(raw)%4))
        a=dict(bufferView=len(j['bufferViews'])-1,type=kind,componentType=typ,count=len(arr))
        if kind=='VEC3':a.update(min=arr.min(0).tolist(),max=arr.max(0).tolist())
        j['accessors'].append(a)
        return len(j['accessors'])-1

    def write(self,dest):
        j=self.doc
        # Smooth along mesh edges and weld duplicate UV seam positions before
        # limiting the influence set. Neighbouring free limbs never bleed together.
        _,first,rev=np.unique(self.p,axis=0,return_index=True,return_inverse=True)
        f=rev[self.faces]
        i=f.ravel();k=f[:,[1,2,0]].ravel()
        A=coo_matrix((np.ones(len(i),np.float32),(i,k)),shape=(len(first),len(first))).tocsr()
        A=A+A.T; A=A.multiply(1/np.maximum(A.sum(1).A,1)).tocsr()
        W=np.stack(self.influences,axis=1)[first].astype('f')
        W[:,0]=np.clip(1-W[:,1:].sum(1),0,1)
        for _ in range(5):W=.58*W+.42*(A@W)
        ids=np.argsort(-W,axis=1)[:,:4]
        weights=np.take_along_axis(W,ids,axis=1)
        weights/=weights.sum(1,keepdims=True)
        assert np.isfinite(weights).all() and np.allclose(weights.sum(1),1,atol=1e-6)
        for attr,arr in [('POSITION',self.p*self.scale),('NORMAL',self.n)]:
            a=j['accessors'][self.prim['attributes'][attr]]
            v=j['bufferViews'][a['bufferView']]
            assert arr.nbytes==v['byteLength']
            self.data[v['byteOffset']:v['byteOffset']+arr.nbytes]=arr.astype('<f4').tobytes()
            if attr=='POSITION':a.update(min=arr.min(0).tolist(),max=arr.max(0).tolist())
        self.prim['attributes'].update(JOINTS_0=self.put(ids[rev],'VEC4',5123),WEIGHTS_0=self.put(weights[rev],'VEC4'))
        # Morph deltas are applied in bind space before the head transform.
        self.prim['targets']=[{'POSITION':self.put(self.blink*self.scale,'VEC3')}]
        j['meshes'][0].update(weights=[0],extras={'targetNames':['Blink']})
        matrices=[]
        for i,name in enumerate(self.ids):
            parent=self.parents[i]
            offset=self.centers[i]-(self.centers[parent] if parent>=0 else 0)
            node=dict(name=name,translation=offset.tolist())
            kids=[m+1 for m,b in enumerate(self.parents) if b==i]
            if kids:node['children']=kids
            j['nodes'].append(node)
            M=np.eye(4);M[:3,3]=-self.centers[i];matrices.append(M.T)
        j['nodes'][0]['skin']=0
        j['scenes'][0]['nodes']=[0,1]
        j['skins']=[dict(skeleton=1,joints=list(range(1,len(self.ids)+1)),inverseBindMatrices=self.put(np.stack(matrices),'MAT4'))]
        j['buffers'][0]['byteLength']=len(self.data)
        j['asset']['generator']='Qiiwu native rig 1'
        raw=json.dumps(j,separators=(',',':')).encode();raw+=b' '*(-len(raw)%4)
        dest.write_bytes(struct.pack('<4sIII4s',b'glTF',2,28+len(raw)+len(self.data),len(raw),b'JSON')+raw+struct.pack('<I4s',len(self.data),b'BIN\0')+self.data)
        print(dest,len(self.ids),'joints',len(self.faces),'triangles, texture sha256',self.color)

def cat(src,dest):
    r=Rig(src,.725)
    for v in [r.p,r.n]:
        x,z=v[:,0].copy(),v[:,2].copy()
        v[:,0]=.25*x+.96824584*z;v[:,2]=.25*z-.96824584*x
    r.p[:,0]-=.042
    x,y,z=r.p.T
    head=ramp(-.12,.045,y+.14*(x-.18))*ramp(-.06,.07,x+.35*y)
    # The scan was looking over its shoulder. Straighten the skull without
    # twisting the chest; preserve the tilt and feathering at the cheek line.
    pivot=[.182,.04,.006]
    eyes=[[.208,.098,-.132],[.351,.115,-.052]]
    r.eyes(eyes,[.069,.063,.059])
    r.p=turn(r.p,pivot,-.95*head).astype('f')
    r.n=turn(r.n,[0,0,0],-.95*head).astype('f')
    x,y,z=r.p.T
    ears=ramp(.21,.322,y)*head
    r.add('Head',pivot,'Body',head-ears)
    for sign,s in [(1,'L'),(-1,'R')]:
        r.add('Ear'+s,[.135,.234,.126*sign],'Head',ears*(sign*z>0))
    nose=turn(np.array([[.303,.063,-.134]]),pivot,-.95)[0]
    r.add('Muzzle',nose,'Head')
    # Four true hip/knee/ankle chains. Paw bones keep toes level in stance.
    for name,front,sign,hip,knee,ankle in [
      ('FL',1,1,[.181,-.121,.124],[.148,-.257,.119],[.225,-.404,.124]),
      ('FR',1,-1,[.131,-.121,-.066],[.082,-.263,-.064],[.156,-.404,-.061]),
      ('HL',-1,1,[-.176,-.113,.114],[-.086,-.253,.127],[-.169,-.404,.14]),
      ('HR',-1,-1,[-.206,-.11,-.101],[-.141,-.257,-.1],[-.248,-.404,-.119])]:
        side=sign*(z-(.036 if front==1 else 0))
        mask=ramp(.027,.145,x*front)*ramp(-.015,.067,side)*ramp(-.098,-.313,y)
        low=ramp(-.199,-.313,y)
        pad=ramp(-.362,-.424,y)
        r.add('Upper'+name,hip,'Body',mask*(1-low))
        r.add('Lower'+name,knee,'Upper'+name,mask*(low-pad))
        r.add('Paw'+name,ankle,'Lower'+name,mask*pad)
    tail=ramp(-.194,-.3,x)*ramp(-.167,-.014,y)
    links=[[-.228,-.053,0],[-.333,.008,-.019],[-.352,.119,-.024],[-.304,.218,-.012],[-.304,.317,-.012],[-.401,.386,-.02]]
    arc=y+np.maximum(-x-.344,0)*ramp(.18,.32,y)*.99
    masks=[np.ones_like(y)]+[ramp(h-.063,h+.063,arc) for h in [.01,.115,.22,.316,.425]]+[np.zeros_like(y)]
    for i,c in enumerate(links):
        r.add('Tail'+str(i),c,'Tail'+str(i-1) if i else 'Body',tail*(masks[i]-masks[i+1]))
    r.write(dest)

def bird(src,dest):
    r=Rig(src,.91)
    x,y,z=r.p.T; reach=abs(z)
    # The inner trailing edge meets the breast along a narrow chord.
    # Constrain the shoulder weights to that chord even on full upstrokes.
    boundary=.17-.024*ramp(-.05,.08,y)
    chord=.042+.18*ramp(.18,.245,reach)
    inside=ramp(chord+.033,chord,abs(x-(-.057+.19*y)))
    wing=ramp(boundary-.004,boundary+.056,reach)*inside*ramp(.16,.086,y+(.16-reach)*.6)
    neck=ramp(.037,.145,y+.19*x)*(1-wing)
    tail=ramp(-.168,-.267,x)*ramp(-.12,-.26,y)
    r.add('Head',[-.025,.106,0],'Body',neck)
    r.add('BeakTip',r.p[x.argmax()],'Head')
    r.add('Tail',[-.183,-.209,0],'Body',tail)
    r.eyes([[.1,.233,-.061],[.061,.237,.116]],[.044,.043,.034])
    for side,s in [(1,'L'),(-1,'R')]:
        feathers=wing*(z*side>0)
        elbow=ramp(.204,.303,reach)
        tip=ramp(.29,.402,reach)
        r.add('Wing'+s,[-.046,-.043,.168*side],'Body',feathers*(1-elbow))
        r.add('Fan'+s,[-.05,.027,.252*side],'Wing'+s,feathers*(elbow-tip))
        r.add('Tip'+s,[-.04,.042,.353*side],'Fan'+s,feathers*tip)
        toes=ramp(-.267,-.317,y)*ramp(-.212,-.109,x)*ramp(.035,.08,z*side)
        r.add('Leg'+s,[-.053,-.27,.092*side],'Body',toes)
    r.write(dest)

if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('folder',type=Path)
    cli.add_argument('output',type=Path)
    opt=cli.parse_args()
    opt.output.mkdir(parents=True,exist_ok=True)
    for name,generate in [('Ginger',cat),('Kingfisher',bird)]:
        generate(opt.folder/(name+'-Qiiwu.glb'),opt.output/(name+'.glb'))
