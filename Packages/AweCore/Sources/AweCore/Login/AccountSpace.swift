// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Observation
import WebKit

@MainActor @Observable
final class AccountSpace {
    static let shared = AccountSpace()
    private static let key = "awe.accounts.v1"
    var book: AccountBook {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(book), forKey: Self.key) }
    }
    @ObservationIgnored private(set) var store: WKWebsiteDataStore
    var vault: Vault { Vault(id: book.active) }

    private init() {
        let saved = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(AccountBook.self, from: $0) } ?? AccountBook()
        book = saved
        store = Self.dataStore(saved.active)
    }

    static func dataStore(_ id: UUID) -> WKWebsiteDataStore {
        id == AccountBook.legacy ? .default() : WKWebsiteDataStore(forIdentifier: id)
    }

    func activate(_ id: UUID, store: WKWebsiteDataStore) {
        self.store = store
        book.register(id)
    }

    func discard(_ id: UUID) {
        guard id != book.active else { return }
        book.remove(id)
        Vault(id: id).delete()
        Task {
            let data = Self.dataStore(id)
            await data.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
            if id != AccountBook.legacy { WKWebsiteDataStore.remove(forIdentifier: id) { _ in } }
        }
    }
}
