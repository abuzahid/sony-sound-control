import Testing
@testable import XM5Control

@Test func firmwareIsComparedByNumberNotText() {
    #expect(FirmwareCheck("2.5.1") == .tested)
    #expect(FirmwareCheck("2.4.1") == .older)
    #expect(FirmwareCheck("1.10.0") == .older)
    #expect(FirmwareCheck("2.10.0") == .newer)
    #expect(FirmwareCheck("2.5") == .older)
    #expect(FirmwareCheck("3.0") == .newer)
}

@Test func unreadableFirmwareIsUnknown() {
    for version in [nil, "", "beta", "2..1", "2.5.1.7"] { #expect(FirmwareCheck(version) == .unknown) }
}

@Test func otherModelsAreNotComparedWithXM5Firmware() {
    #expect(FirmwareCheck("4.5.2", model: "WH-1000XM3") == .otherModel)
}
