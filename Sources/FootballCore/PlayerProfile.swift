import Foundation

enum PlayerProfileDate {
    // v4 gives a full birthday but may only give a contract year and month.
    static func valid(_ text: String?, allowMonth: Bool = false) -> String? {
        guard let text else { return nil }
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3 || (allowMonth && parts.count == 2),
              parts[0].count == 4, parts.dropFirst().allSatisfy({ $0.count == 2 }),
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let year = Int(parts[0]), year > 0, let month = Int(parts[1]), (1...12).contains(month) else { return nil }
        if parts.count == 3 {
            let calendar = FootballCalendar.calendar
            guard let day = Int(parts[2]), let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
                  calendar.component(.day, from: date) == day else { return nil }
        }
        return text
    }
}

public extension Player {
    func age(on date: Date = Date()) -> Int? {
        guard let birthday = PlayerProfileDate.valid(dateOfBirth) else { return nil }
        let parts = birthday.split(separator: "-").compactMap { Int($0) }
        let today = FootballCalendar.calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = today.year, let month = today.month, let day = today.day else { return nil }
        let years = year - parts[0] - ((month, day) < (parts[1], parts[2]) ? 1 : 0)
        return years >= 0 ? years : nil
    }

    func fillingMissing(from other: Player, sameTeam: Bool = true) -> Player {
        guard id == other.id else { return self }
        var result = Player(id: id, officialName: officialName, zhHansName: zhHansName ?? other.zhHansName,
                      nationality: nationality ?? other.nationality, position: position ?? other.position,
                      photoURL: photoURL ?? other.photoURL, shirtNumber: shirtNumber ?? (sameTeam ? other.shirtNumber : nil),
                      dateOfBirth: dateOfBirth ?? other.dateOfBirth, contractUntil: contractUntil ?? (sameTeam ? other.contractUntil : nil))
        result.heightCM = heightCM ?? other.heightCM
        return result
    }
}

extension Player {
    var needsProfileFields: Bool {
        position == nil || shirtNumber == nil || dateOfBirth == nil || nationality == nil || contractUntil == nil
    }
}
