import Foundation
import ProductivityRoutineKit

enum QuranRoutineProvider {
    static let providerID = "com.productivitysuite.quran"

    @MainActor static var manifest: RoutineProviderManifest {
        var value = RoutineActionCatalog.provider(id: providerID)!
        value.iconPNGData = RoutineProviderIcon.currentApplicationPNGData()
        value.updatedAt = .now
        return value
    }

    @MainActor static func publish(using model: QuranReaderModel) async {
        guard let target = try? model.routineRevisionTarget() else { return }
        await RoutineActionClient.shared.publish(manifest)
        let startingAyah = target.range.start.ayahReference
        let complete = model.sessions.contains { session in
            guard Calendar.current.isDateInToday(session.createdAt) else { return false }
            return session.startingAyah == startingAyah || session.ayahs.contains(startingAyah)
        }
        let status = RoutineStatusSnapshot(
                id: "quran.revision.\(target.dateIdentifier)",
                providerID: providerID,
                actionID: "recite-today",
                title: "Recite \(target.surahName)",
                subtitle: "Page \(target.page) · From \(startingAyah)",
                state: complete ? .completed : .pending,
                localDate: .now,
                sortOrder: 0,
                estimatedDurationSeconds: 600,
                configuration: [
                    "page": String(target.page),
                    "rangeStart": target.range.start.description
                ]
        )
        await RoutineActionClient.shared.replaceStatuses(providerID: providerID, actionID: "recite-today", with: [status])
    }
}
