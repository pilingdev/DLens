# DengueLens

**DengueLens** is an Android mobile application built with Flutter for on-device AI mosquito detection, dengue vector identification, symptom-based dengue risk assessment, and community sighting mapping.

> **Disclaimer:** DengueLens is designed for education and early awareness only. AI identifications may not always be accurate, and the symptom assessment does not replace professional medical diagnosis. If you feel unwell or your symptoms worsen, consult a healthcare provider.

---

## Key Features

- **Offline Mosquito Detection & Vector Classification (YOLOv11 + TFLite)**
  - Captures photos via camera or gallery and runs a single-stage **YOLOv11 float32** TensorFlow Lite model (`Model/USEDMODEL/best.tflite`) completely offline on-device.
  - Preprocesses images (EXIF orientation fix, `960×960` grey-114 letterboxing, `[0, 1]` normalization) and runs per-class Non-Maximum Suppression (IoU `0.45`, confidence threshold `0.55`, up to 3 detections) in background isolates to keep the UI responsive.
  - Classifies 5 classes (`Aedes aegypti`, `Aedes albopictus`, `Anopheles`, `Culex`, `non-mosquito`), filtering out `non-mosquito` and flagging dengue vectors:
    - **Aedes aegypti** — `HIGH RISK` (primary dengue vector)
    - **Aedes albopictus** — `MODERATE RISK` (secondary dengue vector)
    - **Culex / Anopheles** — `NOT A VECTOR`
- **Dengue Symptom Risk Assessment**
  - Transparent, rule-based weighted scoring across 8 dengue symptoms (`highFever`, `severeHeadache`, `retroOrbitalPain`, `severeJointMusclePain`, `skinRashBleeding`, `vomitingNausea`, `fatigueLethargic`, `abdominalPain`).
  - Asks whether the user was recently bitten by a dengue vector when opened directly from the **Risk Assessment** tab (and automatically carries over the species when opened from a dengue-vector scan).
  - Applies a `+2` dengue-vector bite bonus (*Aedes aegypti*, *Aedes albopictus*, or self-reported dengue vector bite) when at least one symptom is selected, with a fever gate capping non-fever scores at `Moderate` (`0–4` Low, `5–9` Moderate, `10+` High with fever; max raw score `23`).
- **Community Point Map & Offline Upload Queue**
  - Real-time OpenStreetMap (`flutter_map`) displaying nearby dengue vector sightings within a **100 m** Haversine radius from the past **12 hours**.
  - Uses anonymous Firebase Authentication, Cloud Firestore security rules (`firestore.rules`), composite indexes (`firestore.indexes.json`), and a Hive-backed persistent upload queue with deduplication, exponential backoff, 12-hour expiry quarantine, and a 20-upload/day device cap.
- **Local Scan History**
  - Stores up to 12 scans (FIFO) locally in Hive along with saved images and bounding-box overlays, supporting swipe-to-delete and full history clearing from Settings.
- **Educational Library, Onboarding & Localization**
  - Built-in guide on mosquito species, dengue symptoms, and breeding-site prevention; interactive spotlight onboarding tutorial and camera tips sheet; full **English (`en`)** and **Tagalog (`tl`)** localization.

---

## Tech Stack

| Layer | Technology |
|---|---|
| Framework | Flutter / Dart (`sdk: ^3.10.8`), Android target (`com.denguelens.app`) |
| On-Device ML | TensorFlow Lite (`tflite_flutter`), YOLOv11 (`960×960` float32), `image` |
| State Management | Riverpod (`flutter_riverpod`) |
| Local Storage | Hive (`hive`, `hive_flutter`), `path_provider` |
| Backend & Auth | Firebase Core, Firebase Anonymous Auth, Cloud Firestore |
| Maps & Location | OpenStreetMap (`flutter_map`, `latlong2`), `geolocator`, `connectivity_plus` |
| Localization | `flutter_localizations`, ARB (`en`, `tl`) |

---

## Model Evaluation Summary (YOLOv11)

Evaluation charts are located in `metric_charts/`:

- **Macro-Averaged Performance:** Precision `0.959` · Recall `0.877` · Macro F1 `0.916` (compared against YOLOv9 `83.1%` and YOLOv10 `80.8%` Macro F1)
- **Per-Class mAP@50-95 (5 classes):**
  - `Aedes aegypti`: `0.903`
  - `Aedes albopictus`: `0.670`
  - `Culex`: `0.670`
  - `Anopheles`: `0.583`
  - `Non-mosquito`: `0.523`

---

## Project Structure

```text
DengueLens/
├── android/                     # Android app config, Gradle, ProGuard, signing template
├── assets/images/               # App logo assets
├── Model/
│   ├── USEDMODEL/best.tflite    # Production YOLOv11 float32 TFLite model
│   └── labels_classifier.txt    # Class labels (Aegypti, Albopictus, Anopheles, Culex, non-mosquito)
├── lib/
│   ├── main.dart                # App bootstrap (Firebase, Hive, TFLite, upload queue)
│   ├── firebase_options.dart    # Android Firebase configuration
│   ├── l10n/                    # English & Tagalog ARB files and generated localizations
│   ├── models/                  # Detection/PredictionResult, ScanRecord, Sighting
│   ├── providers/               # Riverpod providers (history, locale)
│   ├── services/                # TfliteService, ScanService, SymptomAssessor, SightingFeedService,
│   │                            # UploadQueueService, HistoryService, LocationService, ConnectivityService
│   ├── Screens/                 # Home tab shell, Result, History, Point Map, Symptom Questionnaire & Result,
│   │                            # Educational Library, Settings, Camera Tips, Tutorial Overlay
│   └── utils/constants.dart     # Centralized thresholds, map radius/TTL, rate limits
├── test/                        # Unit and widget tests
├── firestore.rules              # Cloud Firestore security & validation rules
├── firestore.indexes.json       # Composite index for sightings (lat + timestamp)
└── metric_charts/               # Model evaluation charts
```

---

## Getting Started

### Prerequisites

- **Flutter SDK** (matching Dart `^3.10.8`)
- **Android SDK** & **Java 17**
- Physical Android device or emulator with camera and location support

### Setup & Run (Debug)

```bash
flutter pub get
flutter gen-l10n
flutter run
```

### Run Static Analysis & Tests

```bash
flutter analyze
flutter test
```

### Android Release Build

Release builds require a keystore and `android/key.properties` (never commit either file):

1. Copy `android/key.properties.example` to `android/key.properties`.
2. Fill in `storePassword`, `keyPassword`, `keyAlias`, and `storeFile` (resolved relative to `android/app/`, e.g. `upload-keystore.jks`).
3. Build the release APK or App Bundle:

```bash
flutter build apk --release
# or
flutter build appbundle --release
```

### Deploy Firestore Rules & Indexes

```bash
firebase deploy --only firestore
```
