import SwiftUI

enum HangoutProfile {
    static func ageKey(_ uid: String) -> String { "hangoutAge.\(uid)" }

    static func ageBand(_ uid: String) -> HangoutAgeBand? {
        let age = UserDefaults.standard.integer(forKey: ageKey(uid))
        return (1...120).contains(age) ? HangoutAgeBand(age: age) : nil
    }
}

struct ProfileAgeSection: View {
    let uid: String
    let friends: FriendsManager
    @AppStorage private var savedAge: Int
    @State private var age: String
    @State private var savingAge = false
    @State private var ageMessage: String?

    init(uid: String, friends: FriendsManager) {
        self.uid = uid
        self.friends = friends
        let ageKey = HangoutProfile.ageKey(uid)
        let stored = UserDefaults.standard.integer(forKey: ageKey)
        _savedAge = AppStorage(wrappedValue: 0, ageKey)
        _age = State(initialValue: stored > 0 ? String(stored) : "")
    }

    private var validAge: Bool {
        age.isEmpty || Int(age).map { (1...120).contains($0) } == true
    }

    var body: some View {
        Section {
            TextField("Age (optional)", text: $age)
                .keyboardType(.numberPad)
                .disabled(savingAge)
            Button(savingAge ? "Saving…" : "Save age", action: saveAge)
                .disabled(savingAge || !validAge)
        } header: {
            Text("Age")
        } footer: {
            if let ageMessage {
                Text(ageMessage)
            } else {
                Text("Saving your age shares your age range with friends for hangout ideas. Your exact age stays on this iPhone. Clear the field and save to stop sharing.")
            }
        }
        .listRowBackground(Color.ypSurface)
    }

    private func saveAge() {
        guard validAge, !savingAge else { return }
        savedAge = Int(age) ?? 0
        let band = HangoutProfile.ageBand(uid)
        savingAge = true
        ageMessage = nil
        Task {
            defer { savingAge = false }
            do {
                try await friends.saveHangoutAgeBand(band, uid: uid)
                ageMessage = band == nil ? "Age cleared and sharing stopped." : "Age saved and age range shared with friends."
            } catch {
                ageMessage = "Your age was saved on this iPhone. Couldn’t update sharing. Try again."
            }
        }
    }
}
