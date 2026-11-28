import 'dart:math' as math;

/// Semantic classes required by Michael's first indoor vision model.
enum MichaelVisionLabel { person, table, chair, pillow, television, obstacle }

/// Bounding box normalized to the image dimensions (0..1).
class NormalizedBox {
  const NormalizedBox({required this.left,required this.top,required this.right,required this.bottom});
  final double left,top,right,bottom;
  double get width=>(right-left).clamp(0.0,1.0).toDouble();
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
    final offset=box.centerX-0.5;
    final halfFov=horizontalFovDegrees*math.pi/360;
    return math.atan(2*offset*math.tan(halfFov))*180/math.pi;
  }

  /// Pinhole estimate; valid only when the object's real width is known.
  double? estimateRangeMeters(NormalizedBox box,{required double knownWidthMeters}) {
    final pixels=box.width*imageWidthPixels;
    if(pixels<=0||knownWidthMeters<=0)return null;
    return focalLengthPixels*knownWidthMeters/pixels;
  }
}

/// Converts relative monocular depth to approximate meters using a measured reference.
class MichaelMetricDepthCalibrator {
  double? _metersPerUnit;
  bool get isCalibrated=>_metersPerUnit!=null;
  bool calibrate({required double relativeDepth,required double measuredDistanceMeters}) {
    if(relativeDepth<=0||measuredDistanceMeters<=0)return false;
    _metersPerUnit=measuredDistanceMeters/relativeDepth;
    return true;
  }
  double? toMeters(double relativeDepth) {
    final scale=_metersPerUnit;
    if(scale==null||relativeDepth<=0)return null;
    return relativeDepth*scale;
  }
  void reset()=>_metersPerUnit=null;
}

double michaelWorldBearing({required double robotHeadingDegrees,required double cameraBearingDegrees}) {
  final value=(robotHeadingDegrees+cameraBearingDegrees)%360;
  return value<0?value+360:value;
}
