import Foundation
var checks:[String:Bool]=[:]
var gate=EyeClosureGate();var hits=0
for i in 0...80 {let t=Double(i)*0.1;if gate.update(closed:i%10<2,at:t){hits+=1}}
checks["ordinary_blinks_do_not_trigger"]=hits==0
gate=EyeClosureGate();hits=0
for i in 0...400 {if gate.update(closed:true,at:Double(i)*0.1){hits+=1}}
checks["sustained_closure_triggers_once"]=hits==1
for i in 401...406 {_ = gate.update(closed:false,at:Double(i)*0.1)}
for i in 407...415 {if gate.update(closed:true,at:Double(i)*0.1){hits+=1}}
checks["reopen_rearms_after_cooldown"]=hits==2
gate=EyeClosureGate();hits=0
for i in 0...10 {if gate.update(closed:true,at:Double(i)*0.1){hits+=1}}
for i in 11...20 {_ = gate.update(closed:false,at:Double(i)*0.1)}
for i in 21...80 {if gate.update(closed:true,at:Double(i)*0.1){hits+=1}}
checks["cooldown_blocks_repeat"]=hits==1
gate=EyeClosureGate();_ = gate.update(closed:true,at:0);_ = gate.update(closed:true,at:0.2);_ = gate.update(closed:nil,at:0.3)
checks["lost_face_resets_hold"] = !gate.update(closed:true,at:0.6)
gate=EyeClosureGate();_ = gate.update(closed:true,at:0)
checks["dropped_frames_do_not_complete_hold"] = !gate.update(closed:true,at:1)
gate=EyeClosureGate();_ = gate.update(closed:true,at:0);_ = gate.update(closed:false,at:0.2)
checks["open_eye_cancels_pending_closure"] = !gate.update(closed:true,at:0.5)
print(String(data:try JSONSerialization.data(withJSONObject:checks,options:[.prettyPrinted,.sortedKeys]),encoding:.utf8)!)
assert(checks.values.allSatisfy{$0})
