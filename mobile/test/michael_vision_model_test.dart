import 'package:flutter_test/flutter_test.dart';
import 'package:michael_mobile/services/michael_vision_model.dart';
void main(){
 test('camera geometry estimates bearing and known-size range',(){
  const camera=MichaelCameraCalibration(horizontalFovDegrees:70,imageWidthPixels:1000,focalLengthPixels:714);
  const center=NormalizedBox(left:.4,top:.2,right:.6,bottom:.8);
  expect(camera.bearingDegrees(center).abs(),lessThan(.01));
  expect(camera.estimateRangeMeters(center,knownWidthMeters:.5),closeTo(1.785,0.01));
 });
 test('relative depth requires metric calibration',(){
  final depth=MichaelMetricDepthCalibrator();
  expect(depth.toMeters(2),isNull);
  expect(depth.calibrate(relativeDepth:2,measuredDistanceMeters:1.5),isTrue);
  expect(depth.toMeters(4),closeTo(3,0.001));
 });
 test('world bearing wraps around zero',(){
  expect(michaelWorldBearing(robotHeadingDegrees:350,cameraBearingDegrees:20),closeTo(10,0.001));
 });
}