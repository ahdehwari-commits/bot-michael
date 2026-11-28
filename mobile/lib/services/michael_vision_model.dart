import 'dart:math' as math;

/// Semantic classes required by Michael's first indoor vision model.
enum MichaelVisionLabel { person, table, chair, pillow, television, obstacle }

/// Bounding box normalized to the image dimensions (0..1).
class NormalizedBox {
  const NormalizedBox({required this.left,required this.top,required this.right,required this.bottom});
  final double left,top,right,bottom;
  double get width=>(right-left).clamp(0.0,1.0);
  double get centerX=>(left+right)/2;
}

/// Detection output adapter. A future on-device model will populate these values.
class MichaelVisionDetection {
  const MichaelVisionDetection({required this.label,required this.confidence,required this.box,this.relativeDepth});
  final MichaelVisionLabel label;
  final double confidence;
  final NormalizedBox box;
  /// Relative monocular depth output; not meters until calibrated.
  final double? relativeDepth;
}

class MichaelCameraCalibration {
  const MichaelCameraCalibration({required this.horizontalFovDegrees,required this.imageWidthPixels,required this.focalLengthPixels});
  final double horizontalFovDegrees,imageWidthPixels,focalLengthPixels;

  double bearingDegrees(NormalizedBox box) {
    final normalizedOffset=box.centerX-0.5;
    final halfFov=horizontalFovDegrees*math.pi/360;
    return math.atan(2*normalizedOffset*math.tan(halfFov))*180/math.pi;
  }

  /// Pinhole estimate; valid only when the object's real width is known.
  double? estimateRangeMeters(NormalizedBox box,{required double knownWidthMeters}) {
    final pixelWidth=box.width*imageWidthPixels;
    if(pixelWidth<=0||knownWidthMeters<=0)return null;
    return focalLengthPixels*knownWidthMeters/pixelWidth;
  }
}

/// Converts a model's relative depth values to approximate metric distances
/// using one reference object whose distance is measured during calibration.
class MichaelMetricDepthCalibrator {
  double? _metersPerDepthUnit;
  bool get isCalibrated=>_metersPerDepthUnit!=null;

  bool calibrate({required double relativeDepth,required double measuredDistanceMeters}) {
    if(relativeDepth<=0||measuredDistanceMeters<=0)return false;
    _metersPerDepthUnit=measuredDistanceMeters/relativeDepth;
    return true;
  }

  double? toMeters(double relativeDepth) {
    final scale=_metersPerDepthUnit;
    if(scale==null||relativeDepth<=0)return null;
    return relativeDepth*scale;
  }

  void reset()=>_metersPerDepthUnit=null;
}

/// Relative bearing of a detected object from the robot's current heading.
double michaelWorldBearing({required double robotHeadingDegrees,required double cameraBearingDegrees}) {
  final value=(robotHeadingDegrees+cameraBearingDegrees)%360;
  return value<0?value+360:value;
}
