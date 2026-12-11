import Testing
@testable import MurmureKit

@Test func triggerKeysHaveDistinctKeyCodes() {
    let codes = Set(TriggerKey.allCases.map(\.keyCode))
    #expect(codes.count == TriggerKey.allCases.count)
}
