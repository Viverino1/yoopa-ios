import SwiftUI

enum HangoutProfile {
    static func ageKey(_ uid: String) -> String { "hangoutAge.\(uid)" }

    static func ageBand(_ uid: String) -> HangoutAgeBand? {
        let age = UserDefaults.standard.integer(forKey: ageKey(uid))
        return (1...120).contains(age) ? HangoutAgeBand(age: age) : nil
    }
}

struct HangoutProfileSettings: View {
    let uid: String
    let friends: FriendsManager
    @AppStorage private var savedAge: Int
    @State private var age: String
    @State private var sharesRange: Bool
    @State private var savingAge = false
    @State private var ageMessage: String?

    private var sharingKey: String { "sharesHangoutAge.\(uid)" }

    init(uid: String, friends: FriendsManager) {
        self.uid = uid
        self.friends = friends
        let ageKey = HangoutProfile.ageKey(uid)
        let stored = UserDefaults.standard.integer(forKey: ageKey)
        _savedAge = AppStorage(wrappedValue: 0, ageKey)
        _age = State(initialValue: stored > 0 ? String(stored) : "")
        _sharesRange = State(initialValue: UserDefaults.standard.bool(forKey: "sharesHangoutAge.\(uid)"))
    }

    private var validAge: Bool {
        age.isEmpty || Int(age).map { (1...120).contains($0) } == true
    }

    var body: some View {
        Form {
            Section {
                TextField("Age (optional)", text: $age)
                    .keyboardType(.numberPad)
                Toggle("Share age range with friends", isOn: $sharesRange)
                Button(savingAge ? "Saving…" : "Save age", action: saveAge)
                    .disabled(savingAge || !validAge)
            } header: {
                Text("Age")
            } footer: {
                if let ageMessage {
                    Text(ageMessage)
                } else {
                    Text("Your exact age stays on this device. Suggestions use only the group size, general place type, and known age ranges.")
                }
            }
            .listRowBackground(Color.ypSurface)
        }
        .scrollContentBackground(.hidden)
        .background(.ypBackground)
        .navigationTitle("Hangout ideas")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func saveAge() {
        guard validAge, !savingAge else { return }
        savedAge = Int(age) ?? 0
        let band = sharesRange ? HangoutProfile.ageBand(uid) : nil
        let wasSharing = UserDefaults.standard.bool(forKey: sharingKey)
        guard band != nil || wasSharing else {
            sharesRange = false
            ageMessage = savedAge > 0 ? "Age saved on this iPhone." : "Age cleared."
            return
        }
        savingAge = true
        ageMessage = nil
        Task {
            defer { savingAge = false }
            do {
                try await friends.saveHangoutAgeBand(band, uid: uid)
                UserDefaults.standard.set(band != nil, forKey: sharingKey)
                sharesRange = band != nil
                ageMessage = band == nil ? "Age range sharing is off." : "Age saved and age range shared with friends."
            } catch {
                ageMessage = "Your age was saved on this iPhone. Couldn’t update sharing. Try again."
            }
        }
    }
}
