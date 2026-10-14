import Foundation
import ScreenCaptureKit

let refusal = NSError(domain: SCStreamErrorDomain, code: SCStreamError.Code.userDeclined.rawValue)
let configuration = NSError(domain: SCStreamErrorDomain, code: SCStreamError.Code.invalidParameter.rawValue)
let vision = NSError(domain: "com.apple.Vision", code: 9, userInfo: [NSLocalizedDescriptionKey: "OCR service failed"])
let wrapped = NSError(domain: "capture-wrapper", code: 1, userInfo: [NSUnderlyingErrorKey: refusal])
precondition(recognitionFailureMessage(refusal, stage: .capture).contains("截图权限被系统拒绝"))
precondition(recognitionFailureMessage(wrapped, stage: .capture).contains("截图权限被系统拒绝"))
let configurationMessage = recognitionFailureMessage(configuration, stage: .capture)
precondition(configurationMessage.hasPrefix("截图失败："))
precondition(!configurationMessage.contains("重新授权"))
let visionMessage = recognitionFailureMessage(vision, stage: .ocr)
precondition(visionMessage.hasPrefix("OCR失败："))
precondition(!visionMessage.contains("屏幕录制"))
precondition(visionMessage.contains("com.apple.Vision / 9"))
precondition(!recognitionFailureMessage(refusal, stage: .ocr).contains("截图权限被系统拒绝"))
print("PASS: explicit permission refusal, wrapped refusal, capture errors and OCR errors")
