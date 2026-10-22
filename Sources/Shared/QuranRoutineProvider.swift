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
        do {
            await RoutineActionClient.shared.publish(manifest)
            let complete = model.sessions.contains { session in
                guard let completedAt = session.completedAt, Calendar.current.isDateInToday(completedAt),
                      let range = session.range else { return false }
                return range.start <= target.range.end && target.range.start <= range.end
            }
            let status = RoutineStatusSnapshot(
                id: "quran.revision.\(target.dateIdentifier)",
                providerID: providerID,
                actionID: "recite-today",
                title: "Recite \(target.surahName)",
                subtitle: "Page \(target.page) · \(target.range.citation)",
                state: complete ? .completed : .pending,
                localDate: .now,
                sortOrder: 0,
                estimatedDurationSeconds: 600,
                configuration: [
                    "page": String(target.page),
                    "rangeStart": target.range.start.description,
                    "rangeEnd": target.range.end.description
                ]
            )
            await RoutineActionClient.shared.replaceStatuses(providerID: providerID, actionID: "recite-today", with: [status])
        } catch { }
    }
}
