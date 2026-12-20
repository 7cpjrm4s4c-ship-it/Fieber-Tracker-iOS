import Foundation
import HealthKit

/// Optionaler Export der Fiebermessungen nach HealthKit.
/// Die App schreibt nur Körpertemperatur-Proben und liest keine Gesundheitsdaten.
final class HealthKitService {

    static let shared = HealthKitService()
    private let healthStore = HKHealthStore()
    private var authorized = false

    private init() {}

    func requestAuthorization(completion: ((Bool) -> Void)? = nil) {
        guard HKHealthStore.isHealthDataAvailable() else {
            completion?(false)
            return
        }
        let tempType = HKQuantityType(.bodyTemperature)
        healthStore.requestAuthorization(toShare: [tempType], read: nil) { [weak self] success, _ in
            self?.authorized = success
            DispatchQueue.main.async { completion?(success) }
        }
    }

    func saveTemperature(_ celsius: Double, at date: Date) {
        guard authorized else { return }
        let type = HKQuantityType(.bodyTemperature)
        let quantity = HKQuantity(unit: HKUnit.degreeCelsius(), doubleValue: celsius)
        let sample = HKQuantitySample(type: type, quantity: quantity, start: date, end: date)
        healthStore.save(sample) { _, _ in }
    }
}
