import {smooth} from './attack-timeline.mjs';

// Times on the walking route, with room for braking clear of every turn.
// The first descent, the water and both banks always play uninterrupted.
const desktopStops=[[11,20],[26,30],[36,45]];
const lakeStops=[[39,46],[59,67],[73,76],[81,88]];

function planLap(start,lake,random){
  const windows=lake?lakeStops:desktopStops;
  let remaining=windows.length-(random()<.36?2:1);
  const stops=[];
  for(const [i,[a,b]] of windows.entries()){
    if(!remaining || random()>remaining/(windows.length-i))continue;
    remaining--;
    const back=random()<.38;
    // On the two routes the same side of the head faces opposite directions.
    // A longer glance goes over the shoulder toward the viewer.
    const side=back?(lake?-1:1):(random()<.5?-1:1);
    stops.push({
      at:start+a+(b-a)*random(),
      brake:.4+.16*random(),
      hold:1.45+.85*random(),
      first:side*(.48+.31*random()),
      second:side*(back?1.75+.26*random():-.58-.37*random())
    });
  }
  return stops;
}

// Integral of smoothstep on [0,1]. A complete brake and restart together
// advance the path by exactly one ramp's duration, even at low frame rates.
const travel=u=>u*u*u*(1-.5*u);
function observe(stop,age){
  const {at,brake,hold,first,second}=stop;
  const release=brake+hold, end=release+brake;
  const speed=1-smooth(age/brake)+smooth((age-release)/brake);
  const distance=age<brake?age-brake*travel(age/brake)
    :brake*(.5+travel(Math.max(0,(age-release)/brake)));
  const sweep=smooth((age-brake-.21*hold)/(.42*hold));
  const look=(first+(second-first)*sweep)*smooth(age/brake)*smooth((end-age)/(brake+.36));
  return {clock:at+distance,speed,attention:1-speed,look};
}

export function createCuriosity(random=Math.random){
  let previous,mode,elapsed,nextLap,stops;
  function reset(){previous=undefined;}
  function advance(clock,dt,lake){
    const period=lake?98:50;
    if(previous!==clock || mode!==lake){
      mode=lake;
      elapsed=clock;
      nextLap=Math.floor(Math.max(0,clock)/period)*period;
      stops=[];
    }
    // Elapsed includes the current glance. Remove its extra time once the
    // gait has resumed, so the caller's clock never reverses or skips ahead.
    elapsed+=Math.max(0,dt);
    while(true){
      if(!stops.length && elapsed>=nextLap){
        stops=planLap(nextLap,lake,random).filter(s=>s.at>=clock);
        nextLap+=period;
        continue;
      }
      const stop=stops[0];
      if(!stop || elapsed<stop.at){
        previous=elapsed;
        return {clock:elapsed,speed:1,attention:0,look:0};
      }
      const age=elapsed-stop.at;
      if(age<2*stop.brake+stop.hold){
        const pose=observe(stop,age);
        previous=pose.clock;
        return pose;
      }
      elapsed-=stop.brake+stop.hold;
      stops.shift();
    }
  }
  return {reset,advance};
}
