import Foundation

actor ReferenceAudioProvider {
    private let storage: QuranStorage
    private let session: URLSession
    private let maxAge: TimeInterval = 7 * 24 * 60 * 60

    init(storage: QuranStorage, session: URLSession = .shared) {
        self.storage = storage
        self.session = session
    }

    func localAudio(for ayah: AyahReference) async throws -> URL {
        let localURL = storage.referenceAudioURL(for: ayah)
        if let values = try? localURL.resourceValues(forKeys: [.contentModificationDateKey]),
           let date = values.contentModificationDate,
           Date.now.timeIntervalSince(date) < maxAge {
            return localURL
        }

        let filename = String(format: "%03d%03d.mp3", ayah.surah, ayah.ayah)
        guard let url = URL(string: "https://verses.quran.foundation/Alafasy/mp3/\(filename)") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, !data.isEmpty else {
            throw URLError(.badServerResponse)
        }
        try data.write(to: localURL, options: .atomic)
        return localURL
    }
}
