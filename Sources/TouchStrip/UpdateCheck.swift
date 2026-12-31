import Foundation

/// Finding out whether a newer release exists. Releases are those of the project on GitHub, each
/// tagged v<version>, and GitHub is the only host that is ever asked.
enum UpdateCheck {
    static let repository = "arkadiuszmytnik/touchstrip"

    /// Answers with a description of the newest release that is neither a draft nor a prerelease.
    static let latestRelease = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!

    /// Where the release workflow puts the app of a version.
    static func archive(of version: Version) -> URL {
        URL(string: "https://github.com/\(repository)/releases/download/v\(version)/TouchStrip.zip")!
    }

    /// The question to GitHub. It says which version of TouchStrip asks and nothing about the
    /// Mac: left alone, the system would add its own version and the languages of the user.
    static func request(from current: Version) -> URLRequest {
        var request = URLRequest(url: latestRelease, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("TouchStrip/\(current)", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        return request
    }

    /// How long a check holds before the app asks again by itself.
    static let interval: TimeInterval = 24 * 3600

    enum Outcome: Equatable {
        case upToDate
        case available(Version)
    }

    enum Failure: Error, Equatable {
        /// The project has not published a release.
        case noRelease
        case status(Int)
        /// The answer does not name a version.
        case unreadable
        /// No answer at all, with the reason the system gives.
        case network(String)

        /// The reason for the user, in the language of the app.
        var text: String {
            switch self {
            case .noRelease: return Text.noReleaseYet.localized
            case .status(let status): return Text.githubAnswered.localized(status)
            case .unreadable: return Text.answerNotUnderstood.localized
            case .network(let reason): return reason
            }
        }

        /// The reason for the log, which is kept in English like the output of the installer.
        var englishText: String {
            switch self {
            case .noRelease: return Text.noReleaseYet.rawValue
            case .status(let status): return Text.githubAnswered.english(status)
            case .unreadable: return Text.answerNotUnderstood.rawValue
            case .network(let reason): return reason
            }
        }
    }

    private struct Release: Decodable {
        let tag: String

        enum CodingKeys: String, CodingKey {
            case tag = "tag_name"
        }
    }

    /// What an answer to `latestRelease` means for the version that is running. Only a newer
    /// release is offered: an older one would be a downgrade. Its tag has to be v<version>,
    /// because that is where `archive(of:)` looks for it.
    static func outcome(current: Version, status: Int, body: Data) -> Result<Outcome, Failure> {
        guard status != 404 else { return .failure(.noRelease) }
        guard status == 200 else { return .failure(.status(status)) }
        guard let release = try? JSONDecoder().decode(Release.self, from: body), release.tag.hasPrefix("v"),
              let latest = Version(release.tag) else { return .failure(.unreadable) }
        return .success(latest > current ? .available(latest) : .upToDate)
    }

    /// Whether the last check is a day old. One that lies in the future, after the clock was set
    /// back, would otherwise never come due.
    static func isDue(lastCheck: Date?, now: Date) -> Bool {
        guard let lastCheck else { return true }
        let elapsed = now.timeIntervalSince(lastCheck)
        return elapsed >= interval || elapsed < 0
    }
}
