import 'dart:math' as math;
import 'dart:typed_data';
import 'michael_color_vision.dart';

class GoalObservation {
  const GoalObservation({required this.visible, required this.centerX, required this.centerY, required this.openingHalfWidth, required this.confidence});
  final bool visible;
  final double centerX, centerY, openingHalfWidth, confidence;
  static const missing = GoalObservation(visible:false, centerX:.5, centerY:.5, openingHalfWidth:0, confidence:0);
}

class GoalPostPairDetector {
  const GoalPostPairDetector();
  GoalObservation detect(RgbFrame frame, ColorTarget target, {double minConfidence=.18}) {
    final width=frame.width, height=frame.height, total=width*height;
    final visited=Uint8List(total), queue=List<int>.filled(total,0), blobs=<_GoalBlob>[];
    bool matches(RgbColor c) {
      final dr=c.r-target.color.r, dg=c.g-target.color.g, db=c.b-target.color.b;
      return dr*dr+dg*dg+db*db <= target.tolerance*target.tolerance*3;
    }
    for(var start=0;start<total;start++) {
      if(visited[start]!=0) continue;
      visited[start]=1; final sx=start%width, sy=start~/width;
      if(!matches(frame.pixelAt(sx,sy))) continue;
      var head=0,tail=0,minX=sx,maxX=sx,minY=sy,maxY=sy; queue[tail++]=start;
      while(head<tail) {
        final index=queue[head++], x=index%width, y=index~/width;
        minX=math.min(minX,x); maxX=math.max(maxX,x); minY=math.min(minY,y); maxY=math.max(maxY,y);
        final ns=<int>[if(x>0)index-1,if(x+1<width)index+1,if(y>0)index-width,if(y+1<height)index+width];
        for(final next in ns) { if(visited[next]!=0)continue; visited[next]=1;
          if(matches(frame.pixelAt(next%width,next~/width)))queue[tail++]=next;
        }
      }
      final w=maxX-minX+1,h=maxY-minY+1;
      if(tail>=4&&h>=3&&h/w>=1.15) blobs.add(_GoalBlob((minX+maxX)/2,(minY+maxY)/2,w.toDouble(),h.toDouble(),tail));
    }
    if(blobs.length<2)return GoalObservation.missing;
    _GoalBlob? leftBest,rightBest; var bestScore=0.0;
    for(var i=0;i<blobs.length;i++)for(var j=i+1;j<blobs.length;j++) {
      final a=blobs[i],b=blobs[j],left=a.centerX<b.centerX?a:b,right=identical(left,a)?b:a;
      final avgH=(left.height+right.height)/2,dy=(left.centerY-right.centerY).abs();
      final heightRatio=math.min(left.height,right.height)/math.max(left.height,right.height);
      final separation=right.centerX-left.centerX;
      if(separation<avgH*.65||separation>avgH*5||dy>avgH*.55||heightRatio<.45)continue;
      final score=((1-dy/(avgH*.55))*.55+heightRatio*.45)*math.min(1.0,(left.area+right.area)/20);
      if(score>bestScore){bestScore=score;leftBest=left;rightBest=right;}
    }
    if(leftBest==null||rightBest==null||bestScore<minConfidence)return GoalObservation.missing;
    return GoalObservation(visible:true,centerX:(leftBest.centerX+rightBest.centerX)/2/(width-1),
      centerY:(leftBest.centerY+rightBest.centerY)/2/(height-1),
      openingHalfWidth:(rightBest.centerX-leftBest.centerX)/2/(width-1),
      confidence:bestScore.clamp(0.0,1.0));
  }
}

class _GoalBlob {
  const _GoalBlob(this.centerX,this.centerY,this.width,this.height,this.area);
  final double centerX,centerY,width,height; final int area;
}
class SoccerBallObservation {
  const SoccerBallObservation({required this.visible,required this.x,required this.y,this.confidence=0});
  final bool visible; final double x,y,confidence;
}
class SoccerObstacle {
  const SoccerObstacle({required this.x,required this.y,this.radius=.08});
  final double x,y,radius;
}
enum SoccerRole { attacker, defender }
enum SoccerAction { searchBall, approachBall, getBehindBall, alignToGoal, aimShot, defendGoalLine, interceptThreat, evadeObstacle, safeStop }
class SoccerTacticalInput {
  const SoccerTacticalInput({required this.ball,required this.ownGoal,required this.opponentGoal,required this.role,
    this.obstacles=const [],this.robotX=.5,this.robotY=.82,this.fieldBallThreat=false});
  final SoccerBallObservation ball; final GoalObservation ownGoal,opponentGoal; final SoccerRole role;
  final List<SoccerObstacle> obstacles; final double robotX,robotY; final bool fieldBallThreat;
}
class SoccerTacticalDecision {
  const SoccerTacticalDecision({required this.action,required this.reason,this.targetX,this.targetY,this.confidence=0});
  final SoccerAction action; final String reason; final double? targetX,targetY,confidence;
}

/// Pure tactical planner: returns intent/targets only; never sends hardware commands.
class MichaelSoccerTactics {
  const MichaelSoccerTactics();
  SoccerTacticalDecision decide(SoccerTacticalInput input) {
    final ball=input.ball;
    if(!ball.visible||ball.confidence<.12)return const SoccerTacticalDecision(action:SoccerAction.searchBall,reason:'توپ با اطمینان کافی دیده نمی‌شود؛ جست‌وجو بدون حرکت تهاجمی.');
    final obstacleGap=input.obstacles.map((o)=>_dist(input.robotX,input.robotY,o.x,o.y)-o.radius).fold<double>(1.0,(a,b)=>math.min(a,b).toDouble());
    if(obstacleGap<.10)return const SoccerTacticalDecision(action:SoccerAction.safeStop,reason:'مانع نزدیک است؛ توقف ایمن اولویت دارد.');
    if(input.role==SoccerRole.defender||input.fieldBallThreat) {
      if(!input.ownGoal.visible)return const SoccerTacticalDecision(action:SoccerAction.safeStop,reason:'دروازه خودی دیده نمی‌شود؛ دفاع موقعیتی دقیق مجاز نیست.');
      final gx=input.ownGoal.centerX,gy=input.ownGoal.centerY,dx=ball.x-gx,dy=ball.y-gy,len=math.sqrt(dx*dx+dy*dy);
      if(len<.001)return SoccerTacticalDecision(action:SoccerAction.defendGoalLine,reason:'مرکز دروازه را پوشش بده.',targetX:gx,targetY:gy,confidence:input.ownGoal.confidence);
      return SoccerTacticalDecision(action:_dist(ball.x,ball.y,gx,gy)<.24?SoccerAction.interceptThreat:SoccerAction.defendGoalLine,
        reason:'بین توپ و دروازه خودی قرار بگیر و زاویه شوت را ببند.',
        targetX:(gx+dx/len*.18).clamp(0.0,1.0),targetY:(gy+dy/len*.18).clamp(0.0,1.0),confidence:input.ownGoal.confidence);
    }
    if(!input.opponentGoal.visible)return const SoccerTacticalDecision(action:SoccerAction.getBehindBall,reason:'دروازه حریف دیده نمی‌شود؛ پشت توپ قرار بگیر و شوت کور نزن.');
    final goal=input.opponentGoal,dx=goal.centerX-ball.x,dy=goal.centerY-ball.y,goalDistance=math.sqrt(dx*dx+dy*dy);
    final robotBallDistance=_dist(input.robotX,input.robotY,ball.x,ball.y);
    final aligned=(ball.x-goal.centerX).abs()<=goal.openingHalfWidth*.75+.025;
    if(robotBallDistance<.16&&aligned&&goal.confidence>=.35)
      return SoccerTacticalDecision(action:SoccerAction.aimShot,reason:'توپ نزدیک و دهانه دروازه هم‌راستا است؛ هدف‌گیری شوت.',
        targetX:goal.centerX,targetY:goal.centerY,confidence:goal.confidence);
    if(robotBallDistance<.16) {
      final norm=math.max(.001,goalDistance);
      return SoccerTacticalDecision(action:SoccerAction.getBehindBall,reason:'از پشت توپ نزدیک شو تا آن را به سمت دروازه هدایت کنی.',
        targetX:(ball.x-dx/norm*.11).clamp(0.0,1.0),targetY:(ball.y-dy/norm*.11).clamp(0.0,1.0),confidence:ball.confidence*goal.confidence);
    }
    return SoccerTacticalDecision(action:SoccerAction.approachBall,reason:'توپ را رهگیری کن؛ سپس پشت توپ قرار بگیر و دهانه دروازه را دوباره بررسی کن.',
      targetX:ball.x,targetY:ball.y,confidence:ball.confidence);
  }
  double _dist(double ax,double ay,double bx,double by){final dx=ax-bx,dy=ay-by;return math.sqrt(dx*dx+dy*dy);}
}
