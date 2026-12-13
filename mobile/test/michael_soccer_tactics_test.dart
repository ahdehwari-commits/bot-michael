import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/michael_color_vision.dart';
import 'package:michael_mobile/services/michael_soccer_tactics.dart';

void main() {
  group('goal post detection', () {
    const red=RgbColor(230,25,25);
    test('recognizes two upright posts', () {
      final p=Uint8List(80*60*3);
      for(var y=10;y<=42;y++)for(final x in [20,58])for(var dx=0;dx<4;dx++){
        final i=(y*80+x+dx)*3;p[i]=red.r;p[i+1]=red.g;p[i+2]=red.b;
      }
      final g=const GoalPostPairDetector().detect(RgbFrame(width:80,height:60,pixels:p),const ColorTarget(color:red,tolerance:20));
      expect(g.visible,isTrue);expect(g.centerX,closeTo(.52,.04));expect(g.openingHalfWidth,greaterThan(.15));
    });
    test('rejects a single post', () {
      final p=Uint8List(80*60*3);
      for(var y=10;y<=42;y++)for(var x=20;x<24;x++){final i=(y*80+x)*3;p[i]=red.r;p[i+1]=red.g;p[i+2]=red.b;}
      final g=const GoalPostPairDetector().detect(RgbFrame(width:80,height:60,pixels:p),const ColorTarget(color:red,tolerance:20));
      expect(g.visible,isFalse);
    });
  });
  group('soccer tactical planner', () {
    const own=GoalObservation(visible:true,centerX:.5,centerY:.95,openingHalfWidth:.18,confidence:.9);
    const opponent=GoalObservation(visible:true,centerX:.5,centerY:.05,openingHalfWidth:.18,confidence:.9);
    const planner=MichaelSoccerTactics();
    test('searches when ball is lost', () {
      final d=planner.decide(const SoccerTacticalInput(ball:SoccerBallObservation(visible:false,x:.5,y:.5),ownGoal:own,opponentGoal:opponent,role:SoccerRole.attacker));
      expect(d.action,SoccerAction.searchBall);
    });
    test('defender stands between ball and own goal', () {
      final d=planner.decide(const SoccerTacticalInput(ball:SoccerBallObservation(visible:true,x:.7,y:.55,confidence:.9),ownGoal:own,opponentGoal:opponent,role:SoccerRole.defender));
      expect(d.action,SoccerAction.defendGoalLine);expect(d.targetY,greaterThan(.55));
    });
    test('attacker approaches before shooting', () {
      final d=planner.decide(const SoccerTacticalInput(ball:SoccerBallObservation(visible:true,x:.7,y:.55,confidence:.9),ownGoal:own,opponentGoal:opponent,role:SoccerRole.attacker,robotX:.5,robotY:.9));
      expect(d.action,SoccerAction.approachBall);
    });
    test('does not aim without opponent goal', () {
      final d=planner.decide(const SoccerTacticalInput(ball:SoccerBallObservation(visible:true,x:.5,y:.4,confidence:.9),ownGoal:own,opponentGoal:GoalObservation.missing,role:SoccerRole.attacker));
      expect(d.action,SoccerAction.getBehindBall);
    });
    test('stops for a close obstacle', () {
      final d=planner.decide(const SoccerTacticalInput(ball:SoccerBallObservation(visible:true,x:.5,y:.4,confidence:.9),ownGoal:own,opponentGoal:opponent,role:SoccerRole.attacker,obstacles:[SoccerObstacle(x:.5,y:.8,radius:.12)]));
      expect(d.action,SoccerAction.safeStop);
    });
    test('aims only when close and aligned', () {
      final d=planner.decide(const SoccerTacticalInput(ball:SoccerBallObservation(visible:true,x:.51,y:.1,confidence:.95),ownGoal:own,opponentGoal:opponent,role:SoccerRole.attacker,robotX:.5,robotY:.18));
      expect(d.action,SoccerAction.aimShot);
    });
  });
}
