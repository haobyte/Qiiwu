import Foundation

for wall in [true,false] {
    for small in [true,false] {
        for pause in [true,false] {
            func rate(visible:Bool=true,sleep:Bool=false,covered:Bool=false,show:Bool=false,trick:Bool=false) -> Int {
                FramePacing.rate(visible:visible,suspended:sleep,covered:covered,wallpaper:wall,
                                 performing:show,trick:trick,paused:pause,small:small)
            }
            precondition(rate(visible:false)==0 && rate(sleep:true)==0 && rate(sleep:true,show:true)==0)
            precondition(rate(covered:true)==0)
            precondition(rate(show:true)==30 && rate(covered:true,show:true)==30)
            precondition(rate(trick:true)==30)
            if wall { precondition(rate()==(pause ? 18 : 24)) }
            else if pause { precondition(rate()==0) }
            else { precondition(rate()==(small ? 18 : 24)) }
        }
    }
}
print("Paused, hidden, asleep, covered, visible wallpaper and performance clock checks passed")
