#!/usr/bin/env bash
# Build Flutter web บน Vercel (Vercel ไม่มี Flutter ติดตั้งมาให้ จึงดาวน์โหลดเองตอน build)
set -euo pipefail

# Flutter ต้องใช้ unzip ตอนดาวน์โหลด Dart SDK
if ! command -v unzip >/dev/null 2>&1; then
  (dnf install -y unzip || yum install -y unzip) >/dev/null
fi

FLUTTER_DIR="${HOME}/flutter"
if [ ! -x "${FLUTTER_DIR}/bin/flutter" ]; then
  git clone https://github.com/flutter/flutter.git -b stable --depth 1 "${FLUTTER_DIR}"
fi
export PATH="${FLUTTER_DIR}/bin:${PATH}"

flutter config --no-analytics >/dev/null
flutter --version

# สร้างโฟลเดอร์ web/ ถ้ายังไม่มี (ไม่ทับไฟล์ใน lib/)
if [ ! -f web/index.html ]; then
  flutter create . --project-name phone_bill --org com.example --platforms web
fi

flutter pub get
flutter build web --release
