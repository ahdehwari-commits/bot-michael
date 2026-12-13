# Michael Vision: object learning and pixel-level analysis

Status: approved architecture proposal; not yet integrated into the Android APK.

Target branch: `michael-hybrid-125-weblab-a55`
Architecture branch: `michael-vision-learning-architecture-20261213`

## Goals

- Preserve the existing ML Kit face and object analysis until replacements pass device tests.
- Analyze camera frames locally on the Samsung A55; do not upload camera images by default.
- After analysis, show the selected object's pixel crop and, where available, a segmentation mask.
- Let the user correct the crop, label it, and explicitly approve it before it enters the local visual-example library.
- Re-identify approved examples later using visual embeddings and similarity search.
- Clearly distinguish example-memory updates from actual model-weight training.

## Candidate model/tool roles

| Candidate | Intended role | Decision |
|---|---|---|
| Google ML Kit Object Detection | Existing fast baseline; bounding boxes and coarse labels | Keep as baseline; do not remove |
| MediaPipe Image Segmenter | On-device category/confidence masks for supported task models | First segmentation candidate; verify model/task compatibility and Flutter/Android integration |
| EfficientDet-Lite / compatible TFLite detector | General object detection with a custom trained label set | Candidate for later custom object classes; benchmark model size and latency |
| MobileSAM / lightweight promptable segmentation | User-selected object masks when standard segmentation is insufficient | Research/optional path only; benchmark A55 latency, RAM, thermal behavior, and runtime compatibility before adoption |
| MobileNetV3 / EfficientNet-Lite feature encoder | Embeddings for similarity search against approved visual examples | Candidate for example-based recognition; validate with a held-out image set |

No model is selected solely by reputation. Verify each model's exact artifact, input/output tensor contract, license, runtime support, quantization, and commercial-use conditions before bundling it.

## Processing pipeline

1. Capture or receive a frame.
2. Run the existing detector and face detector.
3. Display detections with bounding boxes, labels, and confidence where available.
4. On selection, crop the original-resolution image using the mapped detection coordinates. Clamp coordinates to image bounds and account for rotation, mirroring, and preview-to-image scaling.
5. Optionally run segmentation for the selected region. Store the binary/category mask separately from the original crop; do not describe a rectangular crop as a pixel-accurate silhouette.
6. Show the crop and mask overlay. Allow the user to adjust the region, rename the object, and reject uncertain/incorrect results.
7. Only after explicit confirmation, save a local example record:
   - stable sample ID and user label
   - original image reference and crop
   - bounding box in original-image coordinates
   - optional segmentation mask
   - image dimensions, rotation, model/version, timestamp
   - optional embedding and quality/confidence metadata
8. At later recognition time, compare an embedding from the new crop against approved examples. Return a match only when similarity and margin thresholds pass; otherwise say unknown/uncertain.
9. Keep an audit trail for rename, correction, and deletion. Provide local export/import later; never silently sync private images.

## Learning semantics

- Adding a labeled crop to the example library is **example-based learning**, not model training.
- The first implementation should use embeddings + nearest-neighbor similarity (with per-label multiple examples and an unknown threshold).
- True model fine-tuning should be a separate, opt-in pipeline requiring a sufficiently large, balanced, reviewed dataset, train/validation split, evaluation report, model versioning, and rollback.
- Never automatically train on an unconfirmed detection or treat face detection as identity recognition.

## A55 acceptance gates

Measure on the physical Samsung A55, not only an emulator:

- cold start and model load time
- median and p95 inference latency
- peak and sustained RAM
- CPU/GPU/NPU delegate behavior and fallback
- thermal throttling during repeated camera use
- battery impact
- accuracy on a user-reviewed test set across lighting, scale, occlusion, and backgrounds
- correctness of crop/mask coordinate mapping for front/back camera and image rotation

Keep the existing baseline available behind a feature flag until the candidate passes all gates. Use throttling and a single-flight inference queue for live frames; do not run overlapping inference jobs.

## Integration phases

1. Add crop preview and user-approved local sample records while retaining ML Kit.
2. Add segmentation behind a feature flag and compare masks against reviewed examples.
3. Add embedding extraction and similarity-based recognition with an explicit unknown state.
4. Benchmark optional promptable segmentation and custom TFLite detection.
5. Only consider fine-tuning after enough reviewed samples exist.

## Current repository observations

- `mobile/lib/michael_vision_page.dart` currently captures a still image and runs ML Kit object and face detection on that image.
- The object detector uses `DetectionMode.single`, `classifyObjects: true`, and `multipleObjects: true`.
- The current UI reports bounding-box dimensions but does not crop and preview each detected object, produce segmentation masks, or maintain an approved visual-example library.
- The current page does not run inference on a continuous camera image stream.
- `mobile/pubspec.yaml` currently includes camera and Google ML Kit packages, but no segmentation, embedding, or custom detector runtime.
- The Web Lab README describes the original web version as a UI/camera preview simulation without object recognition. Do not treat it as an equivalent computer-vision implementation.

## Non-regression requirements

- Keep face detection separate from identity recognition.
- Keep image processing on-device by default.
- Do not change voice, memory, chat, BLE, or motor-safety code as part of vision work.
- Do not remove the existing ML Kit path until the replacement is measured and proven.
- Do not claim live scanning, pixel segmentation, or model training until implemented and tested on the physical A55.
