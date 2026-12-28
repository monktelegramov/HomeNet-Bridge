import Foundation
import Testing
@testable import Runner

struct RunnerTests {
    @Test func keychainRoundTrip() {
        let id = UUID().uuidString
        let key = Data(UUID().uuidString.utf8)
        defer { _ = Vault.remove(id) }
        #expect(Vault.save(id, key))
        #expect(!Vault.save(id, Data()))
        #expect(Vault.read(id) == key)
        #expect(Vault.remove(id))
        #expect(Vault.read(id) == nil)
    }
}
