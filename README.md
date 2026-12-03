# OpenWorldAIStudio — iOS SwiftUI App Source Bundle

## สำคัญ: ข้อจำกัดทางเทคนิคของการสร้างไฟล์ `.ipa`
ไฟล์ `.ipa` (iOS App Store Package) ต้องผ่านการคอมไพล์ด้วย **Apple Xcode / Swift Compiler และ iOS SDK** บนเครื่อง macOS จึงไม่สามารถคอมไพล์เป็นไบนารี `.ipa` สำเร็จรูปจากสภาพแวดล้อม Linux/Cloud ทั่วไปได้โดยตรง

แพ็กเกจ `.zip` นี้ได้จัดโครงสร้างโค้ดทั้งหมดของคุณให้พร้อมสำหรับ:
1. **เปิดรันบน iPhone / iPad ได้ทันที** ผ่านแอป **Swift Playgrounds** (รองรับโครงสร้าง `Package.swift` + `Sources/`)
2. **สร้างไฟล์ `.ipa` อัตโนมัติบนคลาวด์ฟรี (ไม่ต้องใช้ Mac)** ผ่าน **GitHub Actions** (รวมไฟล์ `.github/workflows/build-ipa.yml` และ `project.yml` ไว้ให้แล้ว)
3. **เปิดใน Xcode บน macOS** เพื่อ Build / Archive เป็น `.ipa` ได้ทันที

---

## โครงสร้างไฟล์ในแพ็กเกจ
- `Sources/OpenWorldAIStudioApp.swift` — จุดเริ่มต้นของแอป (`@main`)
- `Sources/WorkflowModels.swift` — โครงสร้างข้อมูล Node, Port, Edge, Workflow และ Geometry
- `Sources/NodeAdapter.swift` — ระบบปลั๊กอิน `NodeAdapter` และโหนดมาตรฐาน
- `Sources/WorkflowEngine.swift` — ระบบประมวลผล Workflow (Sequential / Parallel / Condition / Retry)
- `Sources/WorkflowStore.swift` — ระบบบันทึกข้อมูล JSON ลงในเครื่อง
- `Sources/WorkflowEditorViewModel.swift` — ViewModel ควบคุมการทำงานและเชื่อมต่อเส้น
- `Sources/WorkflowEditorView.swift` — หน้าจอ UI Canvas, โหนด และ Inspector
- `Package.swift` — ไฟล์กำหนดค่า Swift Package
- `project.yml` — ไฟล์กำหนดค่าสำหรับ XcodeGen (เปิดการแชร์ไฟล์ในแอป Files ของ iOS แล้ว)
- `.github/workflows/build-ipa.yml` — สคริปต์สร้างไฟล์ `.ipa` บน GitHub Actions

---

## วิธีสร้างไฟล์ `.ipa` โดยไม่ต้องใช้ Mac (ผ่าน GitHub Actions)
1. แตกไฟล์ `.zip` นี้และอัปโหลดไฟล์ทั้งหมดขึ้น Repository บน GitHub
2. ไปที่แท็บ **Actions** บน GitHub แล้วกดรันเวิร์กโฟลว์ **Build Unsigned iOS IPA**
3. เมื่อรันเสร็จ ดาวน์โหลดไฟล์ `OpenWorldAIStudio.ipa` จากส่วน **Artifacts** และนำไปติดตั้งผ่าน AltStore / SideStore / TrollStore ได้ทันที
