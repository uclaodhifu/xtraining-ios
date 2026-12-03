import Foundation

/// 行李秤实测点（动作进度 % -> 拉力公斤）
struct ScaleReading: Codable, Hashable, Identifiable {
    var id: UUID = UUID()
    var romPercent: Double   // 0...100
    var loadKg: Double       // > 0
}

/// 按机器名保存的空杆曲线与行李秤校准数据
struct MachineCalibration: Codable, Hashable {
    var machineName: String
    var emptyCurve: [Double]? = nil
    var emptyBarKg: Double = 0
    var scaleReadings: [ScaleReading] = []
}

/// 纯函数：空杆自重合并 & 行李秤实测校准
enum ResistanceCalibration {
    /// 总阻力 = 挂片阻力 + 空杆阻力 × (空杆当量 ÷ 挂片总重)
    static func mergeEmptyBar(
        plateCurve: [Double],
        emptyCurve: [Double],
        emptyBarKg: Double,
        plateLoadKg: Double
    ) -> [Double] {
        guard emptyBarKg > 0, plateLoadKg > 0, plateCurve.count == emptyCurve.count else {
            return plateCurve
        }
        let factor = emptyBarKg / plateLoadKg
        return zip(plateCurve, emptyCurve).map { plate, empty in
            plate + empty * factor
        }
    }

    /// 用行李秤读数修正 21 点视频曲线：在各读数位置算「实测 ÷ 视频」比例，线性插值后乘回 21 个节点（返回未归一化值）
    static func applyScaleCalibration(videoCurve: [Double], readings: [ScaleReading]) -> [Double] {
        let valid = readings.filter { $0.loadKg > 0 }.sorted { $0.romPercent < $1.romPercent }
        guard videoCurve.count == ResistancePhysicsEngine.nodeCount, valid.count >= 2 else {
            return videoCurve
        }

        // 计算每个实测点的校准比例 k = loadKg / video(rom)
        let ratios: [(rom: Double, k: Double)] = valid.map { r in
            let v = max(1e-6, interpolate21(videoCurve, atROM: r.romPercent))
            return (r.romPercent, r.loadKg / v)
        }

        return ResistancePhysicsEngine.romNodes.enumerated().map { idx, rom in
            let k = interpolateRatio(ratios, atROM: rom)
            return videoCurve[idx] * k
        }
    }

    private static func interpolate21(_ curve: [Double], atROM rom: Double) -> Double {
        let clamped = min(100, max(0, rom))
        let pos = clamped / 5.0
        let lo = min(curve.count - 1, max(0, Int(floor(pos))))
        let hi = min(curve.count - 1, lo + 1)
        let frac = pos - Double(lo)
        return curve[lo] + (curve[hi] - curve[lo]) * frac
    }

    private static func interpolateRatio(_ points: [(rom: Double, k: Double)], atROM rom: Double) -> Double {
        guard let first = points.first, let last = points.last else { return 1 }
        if rom <= first.rom { return first.k }
        if rom >= last.rom { return last.k }
        for i in 0..<(points.count - 1) {
            let a = points[i], b = points[i + 1]
            if rom >= a.rom && rom <= b.rom {
                let span = b.rom - a.rom
                guard span > 1e-6 else { return a.k }
                let t = (rom - a.rom) / span
                return a.k + (b.k - a.k) * t
            }
        }
        return last.k
    }
}

/// 本地持久化各机器的空杆曲线与行李秤校准（按机器名）
final class ResistanceCalibrationStore {
    static let shared = ResistanceCalibrationStore()
    private let key = "xtraining.resistance.calibrations.v1"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load(machineName: String) -> MachineCalibration? {
        let name = machineName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return all()[name]
    }

    func save(_ cal: MachineCalibration) {
        let name = cal.machineName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var map = all()
        var copy = cal
        copy.machineName = name
        map[name] = copy
        if let data = try? JSONEncoder().encode(map) {
            defaults.set(data, forKey: key)
        }
    }

    private func all() -> [String: MachineCalibration] {
        guard let data = defaults.data(forKey: key),
              let map = try? JSONDecoder().decode([String: MachineCalibration].self, from: data) else {
            return [:]
        }
        return map
    }
}
