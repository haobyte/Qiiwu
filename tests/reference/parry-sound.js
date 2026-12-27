import {HIT,CONTACT,RETURN,BREAK,isRedirect,PERFECT_START,PERFECT_END,PERFECT_RATE} from './palm-parry.mjs';
import {REDIRECT_HIT} from './ricochet.mjs';
import {SHOW} from './cinematic-timeline.mjs';

const perfectDelay=(PERFECT_END-PERFECT_START)*(1-PERFECT_RATE);

// Short resonant transients, moving noise bands and a diffuse stereo tail.
// All times are on the show clock. No recorded sound or network dependency.
function instruments(context,bus,delay){
  const zero=context.currentTime+delay, rate=context.sampleRate;
  let seed=12371;
  const rand=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
  const noise=context.createBuffer(2,Math.ceil(rate*3),rate);
  for(let ch=0;ch<2;ch++){
    const samples=noise.getChannelData(ch);
    for(let i=0;i<samples.length;i++)samples[i]=rand()*2-1;
  }
  // Short, dark room returns, without feeding the delay back into itself.
  const mix=context.createGain();mix.connect(bus);
  for(const [lag,amount,pan] of [[.043,.21,-.62],[.087,.135,.54],[.151,.067,-.15]]){
    const echo=context.createDelay(.25),filter=context.createBiquadFilter();
    const send=context.createGain(),stereo=context.createStereoPanner();
    echo.delayTime.value=lag;send.gain.value=amount;stereo.pan.value=pan;
    filter.type='lowpass';filter.frequency.value=2480;
    mix.connect(echo);echo.connect(filter);filter.connect(send);send.connect(stereo);stereo.connect(bus);
  }
  function envelope(source,at,length,peak,attack,pan){
    const gain=context.createGain(), t=zero+at;
    gain.gain.setValueAtTime(0,t);
    gain.gain.linearRampToValueAtTime(peak,t+attack);
    gain.gain.exponentialRampToValueAtTime(peak*.34,t+attack+(length-attack)*.35);
    gain.gain.exponentialRampToValueAtTime(.00001,t+length);
    source.connect(gain);
    if(pan){
      const position=context.createStereoPanner();
      position.pan.value=pan;gain.connect(position);position.connect(mix);
    }else gain.connect(mix);
  }
  function ring(at,hz,end,length,level,attack=.0015,pan=0){
    const osc=context.createOscillator(), t=zero+at;
    osc.frequency.setValueAtTime(hz,t);
    osc.frequency.exponentialRampToValueAtTime(end,t+length);
    envelope(osc,at,length,level,attack,pan);
    osc.start(t);osc.stop(t+length);
  }
  function air(at,hz,end,q,length,level,attack=.003,pan=0){
    const t=zero+at, source=context.createBufferSource(),filter=context.createBiquadFilter();
    source.buffer=noise;filter.type=q>0?'bandpass':'lowpass';filter.Q.value=q||.7;
    filter.frequency.setValueAtTime(hz,t);
    filter.frequency.exponentialRampToValueAtTime(end,t+length);
    source.connect(filter);envelope(filter,at,length,level,attack,pan);
    source.start(t,rand()*(3-length),length);
  }
  function clang(at,volume,spread){
    // Inharmonic mode pairs keep the shield ring distinct from the debris.
    for(const [f,amp,decay] of [[692,.55,.35],[1442,1,.64],[2213,.79,.47],[3726,.68,.54],[5245,.49,.25],[7376,.22,.22]]){
      ring(at,f,f*.994,decay,volume*amp,.001,spread);
      ring(at+.005,f*1.017,f*1.009,decay*.75,volume*amp*.4,.002,-spread);
    }
  }
  function explosion(at,power,long){
    const tail=long?1.92:.91;
    // Crack, pressure front, rolling aftershocks and a low room return.
    air(at,8250,940,0,.21,.39*power);
    air(at+.008,2600,240,0,.64,.65*power,.018);
    air(at+.019,820,88,0,tail,.91*power,.061);
    ring(at+.01,155,51,.23,.155*power,.006);
    ring(at+.035,86,39,tail*.62,.205*power,.033);
    ring(at+.053,119,68,.48,.083*power,.03);
    for(let i=0;i<(long?8:4);i++){
      const start=at+.066+i*.071+rand()*.052;
      air(start,940+rand()*1100,145,0,.35+rand()*.44,.34*power/(1+i*.19),.024,rand()*1.6-.8);
      air(start,4800,640,1.1,.095+rand()*.16,.105*power,.005,rand()*1.8-.9);
    }
    air(at+.12,2900,130,0,tail,.33*power,.14);
    if(long){
      air(at+.28,385,79,0,2.25,1.3,.22);
      air(at+.21,1490,235,1.9,1.78,.21,.14);
    }
  }
  return {ring,air,clang,explosion,rand};
}

export function scheduleCharge(context,bus,delay=0){
  const {ring,air}=instruments(context,bus,delay);
  const fire=SHOW.fireAt-SHOW.attackAt;
  // A chattering motor closes in on a short lock signal, then stops.
  for(const [i,t] of [0,.56,1.03,1.43,1.79,2.09,2.34,2.55,2.73,2.88].entries()){
    const f=810+25*i;
    air(t,2700,1260,4,.17,.075+i*.004);
    ring(t,f,f*1.014,.092,.032+i*.002);
    ring(t+.013,f*2.13,f*2.07,.084,.017);
  }
  air(.26,180,740,1.8,2.87,.19,2.43);
  air(.67,700,4400,3.7,2.5,.14,2.19);
  ring(fire-.355,1992,1975,.16,.09);
  ring(fire-.35,2957,2910,.13,.036);
  air(fire-.078,710,8100,1.6,.195,.21,.075);
  air(fire,8400,530,1.5,.38,.33);
  ring(fire,2860,425,.084,.047);
  air(fire+.017,6100,760,0,.32,.29,.008);
  ring(fire,218,69,.21,.12);
}

function splash({air,ring,rand},at=0){
  // Displaced water, rising spray, then scattered bubbling droplets.
  ring(at,142,51,.29,.12,.005);
  air(at,1140,130,0,.47,.42,.012);
  air(at+.032,4800,720,1.5,.94,.35,.085);
  for(let i=0;i<12;i++){
    const pan=rand()*1.6-.8,t=at+.07+i*.053+rand()*.047;
    const f=280+rand()*1070;
    air(t,5600,1200,1.2,.19,.092,.005,pan);
    ring(t,f,f*1.66,.046,.016,.003,pan);
  }
}

function shatter({air,ring,rand}){
  air(0,9700,3300,0,.105,.22,.001);
  for(let i=0;i<17;i++){
    const t=.32*(i/17)**2,pan=rand()*1.8-.9;
    const f=1740+rand()*4900,level=.035*(1-i/22);
    air(t,9200,2400,1.8,.043,level*2,.001,pan);
    ring(t,f,f*.986,.095+rand()*.13,level,.001,pan);
    ring(t,f*1.52,f*1.49,.073,level*.4,.001,pan);
  }
}

function redirect(kit,direction,offset){
  const {air,ring,rand}=kit;
  const launch=Math.max(0,RETURN-CONTACT-offset);
  const hit=Math.max(0,REDIRECT_HIT-CONTACT-offset);
  const pan=direction==='left' ? -.72 : direction==='right' ? .72 : 0;
  air(launch,720,7400,2,.43,.35,.21,pan*.5);
  ring(launch,2220,390,.15,.043,.002,pan*.5);
  if(direction==='down')return splash(kit,hit);
  if(direction==='right'){
    // Six successive cuts across the surface, tracking the advancing crest.
    for(let i=0;i<6;i++){
      const t=hit+i*.09,x=.34+i*.11;
      air(t,4100,580,1.3,.35,.21,.018,x);
      air(t,830,160,0,.19,.19,.003,x);
    }
    return;
  }
  air(hit,4200,230,0,.32,.52,.002,pan);
  ring(hit,173,63,.23,.14,.002,pan);
  for(let i=0;i<13;i++){
    const t=hit+.045+i*.063+rand()*.05,x=pan+rand()*.46-.23;
    const f=315+rand()*1350;
    air(t,4700,430,0,.12,.144,.002,x);
    ring(t,f,f*.94,.092,.034,.001,x);
  }
}

export function scheduleParry(context,bus,delay=0,direction='center',offset=0){
  const kit=instruments(context,bus,delay);
  const {ring,air,clang,explosion,rand}=kit;
  // Arrest the incoming shot, let the metal ring, then sweep back to the lens.
  air(0,10200,3400,0,.088,.37,.001);
  clang(0,.103,.24);
  ring(0,350,78,.13,.18);
  if(isRedirect(direction))return redirect(kit,direction,offset);
  const shift=direction==='perfect'?perfectDelay-offset:0;
  const hit=Math.max(0,HIT-CONTACT+shift), burst=hit+BREAK;
  air(.026,5700,920,1.6,.57+Math.max(0,shift),.29,.046);
  air(Math.max(0,.095+shift),606,5530,2.3,.38,.33,.25);
  for(let i=0;i<3;i++)air(Math.max(0,.105+i*.084+shift),5800,1400,3.8,.22,.19,.012,(i-1)*.52);
  explosion(hit,.78,false);
  // Uneven electrical sputters under the cracked shell. Leave a short
  // vacuum before the main detonation instead of a sustained whistle.
  air(hit+.27,320,1520,1.1,1.71,.24,1.46);
  air(hit+.6,2600,6800,2,1.42,.127,1.26);
  for(let i=0;i<17;i++){
    const u=i/17, at=hit+.38+1.60*(1-(1-u)**1.52);
    const f=175+231*u+rand()*26;
    ring(at,f,f*.96,.134,.028);
    ring(at,f*3.04,f*3.13,.095,.017);
    air(at,1700+rand()*5400,1320,1.8,.05+rand()*.074,.125,.003,rand()-.5);
  }
  explosion(burst,1,true);
  // A few heavy pieces, then scattered high ticks. No respawn jingle.
  for(let i=0;i<21;i++){
    const t=burst+.25+1.23*(i/21)**1.48+rand()*.05;
    const pan=rand()*1.64-.82, f=230+rand()*2630;
    const level=(.027+.026*rand())*(1-i/30);
    air(t,6300,1600,0,.09,level*1.8,.001,pan);
    ring(t,f,f*.982,.163,level*.61,.001,pan);
    ring(t,f*2.43,f*2.4,.108,level*.38,.001,pan);
    if(i%4===0)air(t,680,160,0,.28,.17,.008,pan);
  }
}

// Decode the active pack's stereo PCM once per audio context.
export function recordedCues(context,pcm){
  const bank={};
  for(const name of ['charge','parry','miss']){
    const bytes=pcm[name];
    const buffer=context.createBuffer(2,bytes.byteLength/4,44100);
    for(let ch=0;ch<2;ch++){
      const data=buffer.getChannelData(ch);
      for(let i=0,j=ch*2;i<data.length;i++,j+=4){
        data[i]=bytes.getInt16(j,true)/32768;
      }
    }
    bank[name]=(out,delay=0,offset=0,direction='center')=>{
      const perfect=name==='parry' && direction==='perfect';
      const start=context.currentTime+delay;
      // A late frame skips only the source samples consumed by the slowed clock.
      const elapsed=Math.max(0,Math.min(offset,PERFECT_END)-PERFECT_START);
      const position=perfect?offset-elapsed*(1-PERFECT_RATE):offset;
      if(position>=buffer.duration)return;
      const source=context.createBufferSource();
      source.buffer=buffer;
      if(perfect && offset<PERFECT_END){
        source.playbackRate.setValueAtTime(PERFECT_RATE,start+Math.max(0,PERFECT_START-offset));
        source.playbackRate.setValueAtTime(1,start+PERFECT_END-offset);
      }
      source.connect(out);source.start(start,position);
    };
  }
  return bank;
}

export function makeParrySound(){
  let context,bus,bank,cues=null;
  function stop(restarting=false){
    bus?.disconnect();bus=null;
    // Release the output device between performances. A new show prepares
    // its context before starting the clock, so do not suspend that handoff.
    if(!restarting && context?.state==='running')context.suspend?.().catch(()=>{});
  }
  function setCues(next){
    stop();
    bank=null;
    cues=next??null;
  }
  function prepare(){
    if(!window.AudioContext)return;
    try {
      context ??= new AudioContext();
      if(cues)bank??=recordedCues(context,cues);
      context.resume().catch(()=>{});
    } catch { /* Continue the show without an audio device. */ }
  }
  function play(name,delay=0,offset=0,direction='center'){
    if(context?.state!=='running')return false;
    if(!bus){
      bus=context.createGain();bus.connect(context.destination);
    }
    if(name==='shatter')shatter(instruments(context,bus,delay));
    else if(bank && !isRedirect(direction))bank[name](bus,delay,offset,direction);
    else if(name==='charge')scheduleCharge(context,bus,delay);
    else if(name==='parry')scheduleParry(context,bus,delay,direction,offset);
    else instruments(context,bus,delay).explosion(0,.79,false);
    return true;
  }
  return {get cues(){return cues;},setCues,prepare,stop,charge:(delay,offset)=>play('charge',delay,offset),
    play:(offset,direction='center')=>play('parry',0,offset,direction),miss:offset=>play('miss',0,offset),
    shatter:()=>play('shatter')};
}
