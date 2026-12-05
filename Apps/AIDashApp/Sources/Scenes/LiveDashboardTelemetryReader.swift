#if os(macOS)
// swiftlint:disable file_length
import Darwin
import Foundation
import SQLite3
import AIDashCore

public struct AgentRoleEfficiencyRow: Codable, Sendable, Equatable, Identifiable {
    public let roleKey: String
    public let roleLabel: String
    public let roleLabelEn: String?
    public let runsCount: Int
    public let goalsCount: Int
    public let tasksCount: Int
    public let r1Count: Int
    public let r2Count: Int
    public let r3PlusCount: Int
    public let r1PassRate: Double?
    public let medianDurationSec: Double?
    public let p90DurationSec: Double?
    public let estimatedTokens: UInt64
    public let tokenSharePct: Double

    public var id: String { roleKey }

    enum CodingKeys: String, CodingKey {
        case roleKey = "role_key"
        case roleLabel = "role_label"
        case roleLabelEn = "role_label_en"
        case runsCount = "runs_count"
        case goalsCount = "goals_count"
        case tasksCount = "tasks_count"
        case r1Count = "r1_count"
        case r2Count = "r2_count"
        case r3PlusCount = "r3_plus_count"
        case r1PassRate = "r1_pass_rate"
        case medianDurationSec = "median_duration_sec"
        case p90DurationSec = "p90_duration_sec"
        case estimatedTokens = "estimated_tokens"
        case tokenSharePct = "token_share_pct"
    }

    public init(
        roleKey: String,
        roleLabel: String,
        roleLabelEn: String? = nil,
        runsCount: Int = 0,
        goalsCount: Int = 0,
        tasksCount: Int = 0,
        r1Count: Int = 0,
        r2Count: Int = 0,
        r3PlusCount: Int = 0,
        r1PassRate: Double? = nil,
        medianDurationSec: Double? = nil,
        p90DurationSec: Double? = nil,
        estimatedTokens: UInt64 = 0,
        tokenSharePct: Double = 0
    ) {
        self.roleKey = roleKey
        self.roleLabel = roleLabel
        self.roleLabelEn = roleLabelEn
        self.runsCount = runsCount
        self.goalsCount = goalsCount
        self.tasksCount = tasksCount
        self.r1Count = r1Count
        self.r2Count = r2Count
        self.r3PlusCount = r3PlusCount
        self.r1PassRate = r1PassRate
        self.medianDurationSec = medianDurationSec
        self.p90DurationSec = p90DurationSec
        self.estimatedTokens = estimatedTokens
        self.tokenSharePct = tokenSharePct
    }
}

public struct AgentDailyEfficiencyPoint: Codable, Sendable, Equatable, Identifiable {
    public let day: String
    public let goalsCompleted: Int
    public let tasksCompleted: Int
    public let r1Count: Int
    public let r2Count: Int
    public let r3PlusCount: Int
    public let r1PassRate: Double?
    public let medianDurationSec: Double?
    public let p90DurationSec: Double?
    public let blockedEvents: Int
    public let steeringTokens: UInt64
    public let codingTokens: UInt64
    public let totalTokens: UInt64

    public var id: String { day }

    public var shortDayLabel: String {
        day.count >= 10 ? String(day.suffix(5)) : day
    }

    enum CodingKeys: String, CodingKey {
        case day
        case cstDay = "cst_day"
        case goalsCompleted = "goals_completed"
        case tasksCompleted = "tasks_completed"
        case r1Count = "r1_count"
        case r2Count = "r2_count"
        case r3PlusCount = "r3_plus_count"
        case r1PassRate = "r1_pass_rate"
        case medianDurationSec = "median_duration_sec"
        case p90DurationSec = "p90_duration_sec"
        case blockedEvents = "blocked_events"
        case steeringTokens = "steering_tokens"
        case codingTokens = "coding_tokens"
        case totalTokens = "total_tokens"
    }

    public init(
        day: String,
        goalsCompleted: Int = 0,
        tasksCompleted: Int = 0,
        r1Count: Int = 0,
        r2Count: Int = 0,
        r3PlusCount: Int = 0,
        r1PassRate: Double? = nil,
        medianDurationSec: Double? = nil,
        p90DurationSec: Double? = nil,
        blockedEvents: Int = 0,
        steeringTokens: UInt64 = 0,
        codingTokens: UInt64 = 0,
        totalTokens: UInt64 = 0
    ) {
        self.day = day
        self.goalsCompleted = goalsCompleted
        self.tasksCompleted = tasksCompleted
        self.r1Count = r1Count
        self.r2Count = r2Count
        self.r3PlusCount = r3PlusCount
        self.r1PassRate = r1PassRate
        self.medianDurationSec = medianDurationSec
        self.p90DurationSec = p90DurationSec
        self.blockedEvents = blockedEvents
        self.steeringTokens = steeringTokens
        self.codingTokens = codingTokens
        self.totalTokens = totalTokens
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let resolvedDay = (try? container.decode(String.self, forKey: .day))
            ?? (try? container.decode(String.self, forKey: .cstDay))
            ?? ""
        self.day = resolvedDay
        self.goalsCompleted = (try? container.decode(Int.self, forKey: .goalsCompleted)) ?? 0
        self.tasksCompleted = (try? container.decode(Int.self, forKey: .tasksCompleted)) ?? 0
        self.r1Count = (try? container.decode(Int.self, forKey: .r1Count)) ?? 0
        self.r2Count = (try? container.decode(Int.self, forKey: .r2Count)) ?? 0
        self.r3PlusCount = (try? container.decode(Int.self, forKey: .r3PlusCount)) ?? 0
        self.r1PassRate = try? container.decodeIfPresent(Double.self, forKey: .r1PassRate)
        self.medianDurationSec = try? container.decodeIfPresent(Double.self, forKey: .medianDurationSec)
        self.p90DurationSec = try? container.decodeIfPresent(Double.self, forKey: .p90DurationSec)
        self.blockedEvents = (try? container.decode(Int.self, forKey: .blockedEvents)) ?? 0
        self.steeringTokens = (try? container.decode(UInt64.self, forKey: .steeringTokens)) ?? 0
        self.codingTokens = (try? container.decode(UInt64.self, forKey: .codingTokens)) ?? 0
        self.totalTokens = (try? container.decode(UInt64.self, forKey: .totalTokens)) ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(day, forKey: .day)
        try container.encode(goalsCompleted, forKey: .goalsCompleted)
        try container.encode(tasksCompleted, forKey: .tasksCompleted)
        try container.encode(r1Count, forKey: .r1Count)
        try container.encode(r2Count, forKey: .r2Count)
        try container.encode(r3PlusCount, forKey: .r3PlusCount)
        try container.encodeIfPresent(r1PassRate, forKey: .r1PassRate)
        try container.encodeIfPresent(medianDurationSec, forKey: .medianDurationSec)
        try container.encodeIfPresent(p90DurationSec, forKey: .p90DurationSec)
        try container.encode(blockedEvents, forKey: .blockedEvents)
        try container.encode(steeringTokens, forKey: .steeringTokens)
        try container.encode(codingTokens, forKey: .codingTokens)
        try container.encode(totalTokens, forKey: .totalTokens)
    }
}

public struct AgentRoundDistributionSummary: Codable, Sendable, Equatable {
    public let r1Count: Int
    public let r2Count: Int
    public let r3PlusCount: Int
    public let evaluatedTasks: Int
    public let r1PassRate: Double?
    public let medianDurationSec: Double?
    public let p90DurationSec: Double?
    public let steeringTokenShare: Double?
    public let ttftP90Sec: Double?
    public let cacheHitRate: Double?

    enum CodingKeys: String, CodingKey {
        case r1Count = "r1_count"
        case r2Count = "r2_count"
        case r3PlusCount = "r3_plus_count"
        case evaluatedTasks = "evaluated_tasks"
        case r1PassRate = "r1_pass_rate"
        case medianDurationSec = "median_duration_sec"
        case p90DurationSec = "p90_duration_sec"
        case steeringTokenShare = "steering_token_share"
        case ttftP90Sec = "ttft_p90_sec"
        case cacheHitRate = "cache_hit_rate"
    }

    public init(
        r1Count: Int = 0,
        r2Count: Int = 0,
        r3PlusCount: Int = 0,
        evaluatedTasks: Int = 0,
        r1PassRate: Double? = nil,
        medianDurationSec: Double? = nil,
        p90DurationSec: Double? = nil,
        steeringTokenShare: Double? = nil,
        ttftP90Sec: Double? = nil,
        cacheHitRate: Double? = nil
    ) {
        self.r1Count = r1Count
        self.r2Count = r2Count
        self.r3PlusCount = r3PlusCount
        self.evaluatedTasks = evaluatedTasks
        self.r1PassRate = r1PassRate
        self.medianDurationSec = medianDurationSec
        self.p90DurationSec = p90DurationSec
        self.steeringTokenShare = steeringTokenShare
        self.ttftP90Sec = ttftP90Sec
        self.cacheHitRate = cacheHitRate
    }
}

private func saturatingAddInt(_ lhs: Int, _ rhs: Int) -> Int {
    let a = max(0, lhs)
    let b = max(0, rhs)
    let (sum, overflow) = a.addingReportingOverflow(b)
    return overflow ? Int.max : sum
}

private func saturatingAddUInt64(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
    let (sum, overflow) = lhs.addingReportingOverflow(rhs)
    return overflow ? UInt64.max : sum
}

public struct AgentRetroLayerRow: Codable, Sendable, Equatable, Identifiable {
    public let layerKey: String
    public let labelZh: String
    public let labelEn: String
    public let preFixCount: Int
    public let postFixCount: Int
    public let totalCount: Int
    public let affectedSessions: Int
    public let topRoleKey: String?
    public let topRoleLabelZh: String?
    public let topRoleLabelEn: String?
    public let topSkill: String?
    public let topSkillVersion: String?

    public var id: String { layerKey }

    enum CodingKeys: String, CodingKey {
        case layerKey = "layer_key"
        case labelZh = "label_zh"
        case labelEn = "label_en"
        case preFixCount = "pre_fix_count"
        case postFixCount = "post_fix_count"
        case totalCount = "total_count"
        case affectedSessions = "affected_sessions"
        case topRoleKey = "top_role_key"
        case topRoleLabelZh = "top_role_label_zh"
        case topRoleLabelEn = "top_role_label_en"
        case topSkill = "top_skill"
        case topSkillVersion = "top_skill_version"
    }

    public init(
        layerKey: String,
        labelZh: String,
        labelEn: String,
        preFixCount: Int = 0,
        postFixCount: Int = 0,
        totalCount: Int? = nil,
        affectedSessions: Int = 0,
        topRoleKey: String? = nil,
        topRoleLabelZh: String? = nil,
        topRoleLabelEn: String? = nil,
        topSkill: String? = nil,
        topSkillVersion: String? = nil
    ) {
        self.layerKey = layerKey
        self.labelZh = labelZh
        self.labelEn = labelEn
        let safePre = max(0, preFixCount)
        let safePost = max(0, postFixCount)
        self.preFixCount = safePre
        self.postFixCount = safePost
        self.totalCount = max(saturatingAddInt(safePre, safePost), max(0, totalCount ?? 0))
        self.affectedSessions = max(0, affectedSessions)
        self.topRoleKey = topRoleKey
        self.topRoleLabelZh = topRoleLabelZh
        self.topRoleLabelEn = topRoleLabelEn
        self.topSkill = topSkill
        self.topSkillVersion = topSkillVersion
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let key = (try? container.decode(String.self, forKey: .layerKey)) ?? "role"
        let pre = max(0, (try? container.decode(Int.self, forKey: .preFixCount)) ?? 0)
        let post = max(0, (try? container.decode(Int.self, forKey: .postFixCount)) ?? 0)
        let total = max(saturatingAddInt(pre, post), max(0, (try? container.decode(Int.self, forKey: .totalCount)) ?? 0))
        self.layerKey = key
        self.labelZh = (try? container.decode(String.self, forKey: .labelZh)) ?? key
        self.labelEn = (try? container.decode(String.self, forKey: .labelEn)) ?? key
        self.preFixCount = pre
        self.postFixCount = post
        self.totalCount = total
        self.affectedSessions = max(0, (try? container.decode(Int.self, forKey: .affectedSessions)) ?? 0)
        self.topRoleKey = try? container.decodeIfPresent(String.self, forKey: .topRoleKey)
        self.topRoleLabelZh = try? container.decodeIfPresent(String.self, forKey: .topRoleLabelZh)
        self.topRoleLabelEn = try? container.decodeIfPresent(String.self, forKey: .topRoleLabelEn)
        self.topSkill = try? container.decodeIfPresent(String.self, forKey: .topSkill)
        self.topSkillVersion = try? container.decodeIfPresent(String.self, forKey: .topSkillVersion)
    }
}

public struct AgentHorizonWasteItem: Codable, Sendable, Equatable, Identifiable {
    public let categoryKey: String
    public let labelZh: String
    public let labelEn: String
    public let roleKey: String
    public let roleLabelZh: String
    public let roleLabelEn: String
    public let skill: String
    public let wastedTurns: Int
    public let wastedTokens: UInt64
    public let durationSec: Double
    public let tokenSharePct: Double

    public var id: String { "\(categoryKey):\(roleKey):\(skill)" }

    enum CodingKeys: String, CodingKey {
        case categoryKey = "category_key"
        case labelZh = "label_zh"
        case labelEn = "label_en"
        case roleKey = "role_key"
        case roleLabelZh = "role_label_zh"
        case roleLabelEn = "role_label_en"
        case skill
        case wastedTurns = "wasted_turns"
        case wastedTokens = "wasted_tokens"
        case durationSec = "duration_sec"
        case tokenSharePct = "token_share_pct"
    }

    public init(
        categoryKey: String,
        labelZh: String,
        labelEn: String,
        roleKey: String = "writer",
        roleLabelZh: String = "",
        roleLabelEn: String = "",
        skill: String = "unmeasured",
        wastedTurns: Int = 0,
        wastedTokens: UInt64 = 0,
        durationSec: Double = 0,
        tokenSharePct: Double = 0
    ) {
        self.categoryKey = categoryKey
        self.labelZh = labelZh
        self.labelEn = labelEn
        self.roleKey = roleKey
        self.roleLabelZh = roleLabelZh
        self.roleLabelEn = roleLabelEn
        self.skill = skill
        self.wastedTurns = max(0, wastedTurns)
        self.wastedTokens = wastedTokens
        self.durationSec = max(0, durationSec)
        self.tokenSharePct = max(0, tokenSharePct)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let catKey = (try? container.decode(String.self, forKey: .categoryKey)) ?? "context_carry"
        let rKey = (try? container.decode(String.self, forKey: .roleKey)) ?? "writer"
        self.categoryKey = catKey
        self.labelZh = (try? container.decode(String.self, forKey: .labelZh)) ?? catKey
        self.labelEn = (try? container.decode(String.self, forKey: .labelEn)) ?? catKey
        self.roleKey = rKey
        self.roleLabelZh = (try? container.decode(String.self, forKey: .roleLabelZh)) ?? rKey
        self.roleLabelEn = (try? container.decode(String.self, forKey: .roleLabelEn)) ?? rKey
        self.skill = (try? container.decode(String.self, forKey: .skill)) ?? "unmeasured"
        self.wastedTurns = max(0, (try? container.decode(Int.self, forKey: .wastedTurns)) ?? 0)
        self.wastedTokens = (try? container.decode(UInt64.self, forKey: .wastedTokens)) ?? 0
        self.durationSec = max(0, (try? container.decode(Double.self, forKey: .durationSec)) ?? 0)
        self.tokenSharePct = max(0, (try? container.decode(Double.self, forKey: .tokenSharePct)) ?? 0)
    }
}

public struct AgentHorizonWasteSummary: Codable, Sendable, Equatable {
    public let wastedTurnsTotal: Int
    public let wastedTokensTotal: UInt64
    public let items: [AgentHorizonWasteItem]

    enum CodingKeys: String, CodingKey {
        case wastedTurnsTotal = "wasted_turns_total"
        case wastedTokensTotal = "wasted_tokens_total"
        case items
    }

    public init(
        wastedTurnsTotal: Int = 0,
        wastedTokensTotal: UInt64 = 0,
        items: [AgentHorizonWasteItem] = []
    ) {
        self.wastedTurnsTotal = max(0, wastedTurnsTotal)
        self.wastedTokensTotal = wastedTokensTotal
        self.items = items
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedItems = (try? container.decode([AgentHorizonWasteItem].self, forKey: .items)) ?? []
        self.items = decodedItems
        self.wastedTurnsTotal = max(
            0,
            (try? container.decode(Int.self, forKey: .wastedTurnsTotal))
                ?? decodedItems.reduce(0) { saturatingAddInt($0, $1.wastedTurns) }
        )
        self.wastedTokensTotal = (try? container.decode(UInt64.self, forKey: .wastedTokensTotal))
            ?? decodedItems.reduce(UInt64(0)) { saturatingAddUInt64($0, $1.wastedTokens) }
    }
}

public struct AgentRetroSkillWatermark: Codable, Sendable, Equatable, Identifiable {
    public let skill: String
    public let skillVersion: String?
    public let preFixCount: Int
    public let postFixCount: Int
    public let status: String
    public let sourceAsOf: String?

    public var id: String { skill }

    enum CodingKeys: String, CodingKey {
        case skill
        case skillVersion = "skill_version"
        case preFixCount = "pre_fix_count"
        case postFixCount = "post_fix_count"
        case status
        case sourceAsOf = "source_as_of"
    }

    public init(
        skill: String,
        skillVersion: String? = nil,
        preFixCount: Int = 0,
        postFixCount: Int = 0,
        status: String = "observing",
        sourceAsOf: String? = nil
    ) {
        self.skill = skill
        self.skillVersion = skillVersion
        self.preFixCount = max(0, preFixCount)
        self.postFixCount = max(0, postFixCount)
        self.status = status
        self.sourceAsOf = sourceAsOf
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.skill = (try? container.decode(String.self, forKey: .skill)) ?? ""
        self.skillVersion = try? container.decodeIfPresent(String.self, forKey: .skillVersion)
        self.preFixCount = max(0, (try? container.decode(Int.self, forKey: .preFixCount)) ?? 0)
        self.postFixCount = max(0, (try? container.decode(Int.self, forKey: .postFixCount)) ?? 0)
        self.status = (try? container.decode(String.self, forKey: .status)) ?? "observing"
        self.sourceAsOf = try? container.decodeIfPresent(String.self, forKey: .sourceAsOf)
    }
}

public struct AgentRetroWorkbenchSummary: Codable, Sendable, Equatable {
    public let coverageStatus: String
    public let sampleSize: Int
    public let sourceAsOf: String?
    public let windowCST: String
    public let preFixTotal: Int
    public let postFixTotal: Int
    public let layers: [AgentRetroLayerRow]
    public let horizonWaste: AgentHorizonWasteSummary
    public let skillWatermarks: [AgentRetroSkillWatermark]

    enum CodingKeys: String, CodingKey {
        case coverageStatus = "coverage_status"
        case sampleSize = "sample_size"
        case sourceAsOf = "source_as_of"
        case windowCST = "window_cst"
        case preFixTotal = "pre_fix_total"
        case postFixTotal = "post_fix_total"
        case layers
        case horizonWaste = "horizon_waste"
        case skillWatermarks = "skill_watermarks"
    }

    public init(
        coverageStatus: String = "unknown",
        sampleSize: Int = 0,
        sourceAsOf: String? = nil,
        windowCST: String = "14d",
        preFixTotal: Int = 0,
        postFixTotal: Int = 0,
        layers: [AgentRetroLayerRow] = [],
        horizonWaste: AgentHorizonWasteSummary = AgentHorizonWasteSummary(),
        skillWatermarks: [AgentRetroSkillWatermark] = []
    ) {
        self.coverageStatus = coverageStatus
        self.sampleSize = max(0, sampleSize)
        self.sourceAsOf = sourceAsOf
        self.windowCST = windowCST
        self.preFixTotal = max(0, preFixTotal)
        self.postFixTotal = max(0, postFixTotal)
        self.layers = layers
        self.horizonWaste = horizonWaste
        self.skillWatermarks = skillWatermarks.filter { !SkillsPseudoSkillGuard.isPseudoSkill($0.skill) }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedLayers = (try? container.decode([AgentRetroLayerRow].self, forKey: .layers)) ?? []
        let decodedHorizon = (try? container.decode(AgentHorizonWasteSummary.self, forKey: .horizonWaste))
            ?? AgentHorizonWasteSummary()
        let decodedWatermarks = ((try? container.decode([AgentRetroSkillWatermark].self, forKey: .skillWatermarks)) ?? [])
            .filter { !$0.skill.isEmpty && !SkillsPseudoSkillGuard.isPseudoSkill($0.skill) }
        self.coverageStatus = (try? container.decode(String.self, forKey: .coverageStatus)) ?? "unknown"
        self.sampleSize = max(0, (try? container.decode(Int.self, forKey: .sampleSize)) ?? 0)
        self.sourceAsOf = try? container.decodeIfPresent(String.self, forKey: .sourceAsOf)
        self.windowCST = (try? container.decode(String.self, forKey: .windowCST)) ?? "14d"
        self.preFixTotal = max(
            0,
            (try? container.decode(Int.self, forKey: .preFixTotal))
                ?? decodedLayers.reduce(0) { saturatingAddInt($0, $1.preFixCount) }
        )
        self.postFixTotal = max(
            0,
            (try? container.decode(Int.self, forKey: .postFixTotal))
                ?? decodedLayers.reduce(0) { saturatingAddInt($0, $1.postFixCount) }
        )
        self.layers = decodedLayers
        self.horizonWaste = decodedHorizon
        self.skillWatermarks = decodedWatermarks
    }
}

private func clampFiniteDouble(_ value: Double, min lower: Double, max upper: Double) -> Double {
    guard value.isFinite else { return lower }
    return min(max(value, lower), upper)
}

private func clampOptionalPct(_ value: Double?) -> Double? {
    guard let value, value.isFinite else { return nil }
    return min(max(value, 0), 100)
}

private func clampOptionalDeltaPct(_ value: Double?) -> Double? {
    guard let value, value.isFinite else { return nil }
    return min(max(value, -100), 100)
}

private func clampOptionalDuration(_ value: Double?, allowNegative: Bool = false) -> Double? {
    guard let value, value.isFinite else { return nil }
    let maxDur = 365.0 * 86_400.0
    return min(max(value, allowNegative ? -maxDur : 0), maxDur)
}

public struct WorkStatusActionSplit: Codable, Sendable, Equatable {
    public let totalCalls: Int
    public let searchReadCalls: Int
    public let codeEditCalls: Int
    public let verifyScriptCalls: Int
    public let spinReworkCalls: Int
    public let searchReadPct: Double
    public let codeEditPct: Double
    public let verifyScriptPct: Double
    public let spinReworkPct: Double

    enum CodingKeys: String, CodingKey {
        case totalCalls = "total_calls"
        case searchReadCalls = "search_read_calls"
        case codeEditCalls = "code_edit_calls"
        case verifyScriptCalls = "verify_script_calls"
        case spinReworkCalls = "spin_rework_calls"
        case searchReadPct = "search_read_pct"
        case codeEditPct = "code_edit_pct"
        case verifyScriptPct = "verify_script_pct"
        case spinReworkPct = "spin_rework_pct"
    }

    public init(
        totalCalls: Int? = nil,
        searchReadCalls: Int = 0,
        codeEditCalls: Int = 0,
        verifyScriptCalls: Int = 0,
        spinReworkCalls: Int = 0,
        searchReadPct: Double? = nil,
        codeEditPct: Double? = nil,
        verifyScriptPct: Double? = nil,
        spinReworkPct: Double? = nil
    ) {
        let sr = max(0, searchReadCalls)
        let ce = max(0, codeEditCalls)
        let vs = max(0, verifyScriptCalls)
        let sw = max(0, spinReworkCalls)
        let sumCalls = saturatingAddInt(saturatingAddInt(sr, ce), saturatingAddInt(vs, sw))
        let resolvedTotal = max(0, totalCalls ?? sumCalls)
        self.totalCalls = resolvedTotal
        self.searchReadCalls = sr
        self.codeEditCalls = ce
        self.verifyScriptCalls = vs
        self.spinReworkCalls = sw
        let denom = sumCalls > 0 ? Double(sumCalls) : 0
        let defaultSR = denom > 0 ? (100.0 * Double(sr) / denom) : 0
        let defaultCE = denom > 0 ? (100.0 * Double(ce) / denom) : 0
        let defaultVS = denom > 0 ? (100.0 * Double(vs) / denom) : 0
        let defaultSW = denom > 0 ? max(0, 100.0 - defaultSR - defaultCE - defaultVS) : 0
        self.searchReadPct = clampFiniteDouble(searchReadPct ?? defaultSR, min: 0, max: 100)
        self.codeEditPct = clampFiniteDouble(codeEditPct ?? defaultCE, min: 0, max: 100)
        self.verifyScriptPct = clampFiniteDouble(verifyScriptPct ?? defaultVS, min: 0, max: 100)
        self.spinReworkPct = clampFiniteDouble(spinReworkPct ?? defaultSW, min: 0, max: 100)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let sr = max(0, (try? container.decode(Int.self, forKey: .searchReadCalls)) ?? 0)
        let ce = max(0, (try? container.decode(Int.self, forKey: .codeEditCalls)) ?? 0)
        let vs = max(0, (try? container.decode(Int.self, forKey: .verifyScriptCalls)) ?? 0)
        let sw = max(0, (try? container.decode(Int.self, forKey: .spinReworkCalls)) ?? 0)
        self.init(
            totalCalls: try? container.decode(Int.self, forKey: .totalCalls),
            searchReadCalls: sr,
            codeEditCalls: ce,
            verifyScriptCalls: vs,
            spinReworkCalls: sw,
            searchReadPct: try? container.decode(Double.self, forKey: .searchReadPct),
            codeEditPct: try? container.decode(Double.self, forKey: .codeEditPct),
            verifyScriptPct: try? container.decode(Double.self, forKey: .verifyScriptPct),
            spinReworkPct: try? container.decode(Double.self, forKey: .spinReworkPct)
        )
    }
}

public struct WorkStatusPulseSummary: Codable, Sendable, Equatable {
    public let goalsCount: Int
    public let bucketsCount: Int
    public let sessionsCount: Int
    public let durationSec: Double
    public let totalTokens: UInt64
    public let filesChangedCount: Int
    public let commitsCount: Int
    public let prsTouchedCount: Int
    public let actionSplit: WorkStatusActionSplit

    enum CodingKeys: String, CodingKey {
        case goalsCount = "goals_count"
        case bucketsCount = "buckets_count"
        case sessionsCount = "sessions_count"
        case durationSec = "duration_sec"
        case totalTokens = "total_tokens"
        case filesChangedCount = "files_changed_count"
        case commitsCount = "commits_count"
        case prsTouchedCount = "prs_touched_count"
        case actionSplit = "action_split"
    }

    public init(
        goalsCount: Int = 0,
        bucketsCount: Int = 0,
        sessionsCount: Int = 0,
        durationSec: Double = 0,
        totalTokens: UInt64 = 0,
        filesChangedCount: Int = 0,
        commitsCount: Int = 0,
        prsTouchedCount: Int = 0,
        actionSplit: WorkStatusActionSplit = WorkStatusActionSplit()
    ) {
        self.goalsCount = max(0, goalsCount)
        self.bucketsCount = max(0, bucketsCount)
        self.sessionsCount = max(0, sessionsCount)
        self.durationSec = max(0, durationSec)
        self.totalTokens = totalTokens
        self.filesChangedCount = max(0, filesChangedCount)
        self.commitsCount = max(0, commitsCount)
        self.prsTouchedCount = max(0, prsTouchedCount)
        self.actionSplit = actionSplit
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.goalsCount = max(0, (try? container.decode(Int.self, forKey: .goalsCount)) ?? 0)
        self.bucketsCount = max(0, (try? container.decode(Int.self, forKey: .bucketsCount)) ?? 0)
        self.sessionsCount = max(0, (try? container.decode(Int.self, forKey: .sessionsCount)) ?? 0)
        self.durationSec = max(0, (try? container.decode(Double.self, forKey: .durationSec)) ?? 0)
        self.totalTokens = (try? container.decode(UInt64.self, forKey: .totalTokens)) ?? 0
        self.filesChangedCount = max(0, (try? container.decode(Int.self, forKey: .filesChangedCount)) ?? 0)
        self.commitsCount = max(0, (try? container.decode(Int.self, forKey: .commitsCount)) ?? 0)
        self.prsTouchedCount = max(0, (try? container.decode(Int.self, forKey: .prsTouchedCount)) ?? 0)
        self.actionSplit = (try? container.decode(WorkStatusActionSplit.self, forKey: .actionSplit))
            ?? WorkStatusActionSplit()
    }
}

public struct WorkStatusGoalSkillTouch: Codable, Sendable, Equatable, Identifiable {
    public let skill: String
    public let sessionLoads: Int
    public let referenceSessions: Int
    public let scriptSessions: Int
    public let usedReference: Bool
    public let usedScript: Bool
    public let emptyLoad: Bool

    public var id: String { skill }

    enum CodingKeys: String, CodingKey {
        case skill
        case sessionLoads = "session_loads"
        case referenceSessions = "reference_sessions"
        case scriptSessions = "script_sessions"
        case usedReference = "used_reference"
        case usedScript = "used_script"
        case emptyLoad = "empty_load"
    }

    public init(
        skill: String,
        sessionLoads: Int = 1,
        referenceSessions: Int = 0,
        scriptSessions: Int = 0,
        usedReference: Bool? = nil,
        usedScript: Bool? = nil,
        emptyLoad: Bool? = nil
    ) {
        self.skill = skill
        self.sessionLoads = max(0, sessionLoads)
        let refS = max(0, referenceSessions)
        let scrS = max(0, scriptSessions)
        self.referenceSessions = refS
        self.scriptSessions = scrS
        let uRef = usedReference ?? (refS > 0)
        let uScr = usedScript ?? (scrS > 0)
        self.usedReference = uRef
        self.usedScript = uScr
        self.emptyLoad = emptyLoad ?? (!uRef && !uScr)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let sk = (try? container.decode(String.self, forKey: .skill)) ?? ""
        let loads = max(0, (try? container.decode(Int.self, forKey: .sessionLoads)) ?? 1)
        let refS = max(0, (try? container.decode(Int.self, forKey: .referenceSessions)) ?? 0)
        let scrS = max(0, (try? container.decode(Int.self, forKey: .scriptSessions)) ?? 0)
        self.init(
            skill: sk,
            sessionLoads: loads,
            referenceSessions: refS,
            scriptSessions: scrS,
            usedReference: try? container.decode(Bool.self, forKey: .usedReference),
            usedScript: try? container.decode(Bool.self, forKey: .usedScript),
            emptyLoad: try? container.decode(Bool.self, forKey: .emptyLoad)
        )
    }
}

public struct WorkStatusSessionSkillTouch: Codable, Sendable, Equatable, Identifiable {
    public let skill: String
    public let usedReference: Bool
    public let usedScript: Bool
    public let emptyLoad: Bool

    public var id: String { skill }

    enum CodingKeys: String, CodingKey {
        case skill
        case usedReference = "used_reference"
        case usedScript = "used_script"
        case emptyLoad = "empty_load"
    }

    public init(
        skill: String,
        usedReference: Bool = false,
        usedScript: Bool = false,
        emptyLoad: Bool? = nil
    ) {
        self.skill = skill
        self.usedReference = usedReference
        self.usedScript = usedScript
        self.emptyLoad = emptyLoad ?? (!usedReference && !usedScript)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let sk = (try? container.decode(String.self, forKey: .skill)) ?? ""
        let uRef = (try? container.decode(Bool.self, forKey: .usedReference)) ?? false
        let uScr = (try? container.decode(Bool.self, forKey: .usedScript)) ?? false
        self.init(
            skill: sk,
            usedReference: uRef,
            usedScript: uScr,
            emptyLoad: try? container.decode(Bool.self, forKey: .emptyLoad)
        )
    }
}

public struct WorkStatusGoalOutputs: Codable, Sendable, Equatable {
    public let filesChangedCount: Int
    public let commitsCount: Int
    public let prNumber: Int?
    public let sessionCount: Int

    enum CodingKeys: String, CodingKey {
        case filesChangedCount = "files_changed_count"
        case commitsCount = "commits_count"
        case prNumber = "pr_number"
        case sessionCount = "session_count"
    }

    public init(
        filesChangedCount: Int = 0,
        commitsCount: Int = 0,
        prNumber: Int? = nil,
        sessionCount: Int = 0
    ) {
        self.filesChangedCount = max(0, filesChangedCount)
        self.commitsCount = max(0, commitsCount)
        self.prNumber = prNumber.flatMap { $0 > 0 ? $0 : nil }
        self.sessionCount = max(0, sessionCount)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            filesChangedCount: (try? container.decode(Int.self, forKey: .filesChangedCount)) ?? 0,
            commitsCount: (try? container.decode(Int.self, forKey: .commitsCount)) ?? 0,
            prNumber: try? container.decodeIfPresent(Int.self, forKey: .prNumber),
            sessionCount: (try? container.decode(Int.self, forKey: .sessionCount)) ?? 0
        )
    }
}

public struct WorkStatusSessionOutputs: Codable, Sendable, Equatable {
    public let filesChangedCount: Int
    public let commitsCount: Int
    public let prNumber: Int?

    enum CodingKeys: String, CodingKey {
        case filesChangedCount = "files_changed_count"
        case commitsCount = "commits_count"
        case prNumber = "pr_number"
    }

    public init(
        filesChangedCount: Int = 0,
        commitsCount: Int = 0,
        prNumber: Int? = nil
    ) {
        self.filesChangedCount = max(0, filesChangedCount)
        self.commitsCount = max(0, commitsCount)
        self.prNumber = prNumber.flatMap { $0 > 0 ? $0 : nil }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            filesChangedCount: (try? container.decode(Int.self, forKey: .filesChangedCount)) ?? 0,
            commitsCount: (try? container.decode(Int.self, forKey: .commitsCount)) ?? 0,
            prNumber: try? container.decodeIfPresent(Int.self, forKey: .prNumber)
        )
    }
}

public struct WorkStatusAISignal: Codable, Sendable, Equatable, Identifiable {
    public let kind: String
    public let severity: String
    public let target: String
    public let labelZh: String
    public let labelEn: String

    public var id: String { "\(kind):\(target):\(labelZh)" }

    enum CodingKeys: String, CodingKey {
        case kind
        case severity
        case target
        case labelZh = "label_zh"
        case labelEn = "label_en"
    }

    public init(
        kind: String,
        severity: String = "info",
        target: String = "workflow",
        labelZh: String,
        labelEn: String
    ) {
        self.kind = kind
        self.severity = severity
        self.target = target
        self.labelZh = labelZh
        self.labelEn = labelEn
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let k = (try? container.decode(String.self, forKey: .kind)) ?? "signal"
        let zh = (try? container.decode(String.self, forKey: .labelZh)) ?? k
        let en = (try? container.decode(String.self, forKey: .labelEn)) ?? zh
        self.init(
            kind: k,
            severity: (try? container.decode(String.self, forKey: .severity)) ?? "info",
            target: (try? container.decode(String.self, forKey: .target)) ?? "workflow",
            labelZh: zh,
            labelEn: en
        )
    }
}

public struct WorkStatusSessionReceipt: Codable, Sendable, Equatable, Identifiable {
    public let sessionUID: String
    public let sessionIDShort: String
    public let source: String
    public let roleKey: String
    public let roleLabelZh: String
    public let roleLabelEn: String
    public let modelID: String?
    public let branch: String?
    public let summaryLabel: String?
    public let startedAt: String?
    public let endedAt: String?
    public let cstDay: String?
    public let durationSec: Double
    public let turnCount: Int
    public let totalTokens: UInt64
    public let skillsUsed: [WorkStatusSessionSkillTouch]
    public let actionSplit: WorkStatusActionSplit
    public let outputs: WorkStatusSessionOutputs

    public var id: String { sessionUID.isEmpty ? sessionIDShort : sessionUID }

    enum CodingKeys: String, CodingKey {
        case sessionUID = "session_uid"
        case sessionIDShort = "session_id_short"
        case source
        case roleKey = "role_key"
        case roleLabelZh = "role_label_zh"
        case roleLabelEn = "role_label_en"
        case modelID = "model_id"
        case branch
        case summaryLabel = "summary_label"
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case cstDay = "cst_day"
        case durationSec = "duration_sec"
        case turnCount = "turn_count"
        case totalTokens = "total_tokens"
        case skillsUsed = "skills_used"
        case actionSplit = "action_split"
        case outputs
    }

    public init(
        sessionUID: String,
        sessionIDShort: String,
        source: String = "copilot_cli",
        roleKey: String = "writer",
        roleLabelZh: String = "",
        roleLabelEn: String = "",
        modelID: String? = nil,
        branch: String? = nil,
        summaryLabel: String? = nil,
        startedAt: String? = nil,
        endedAt: String? = nil,
        cstDay: String? = nil,
        durationSec: Double = 0,
        turnCount: Int = 0,
        totalTokens: UInt64 = 0,
        skillsUsed: [WorkStatusSessionSkillTouch] = [],
        actionSplit: WorkStatusActionSplit = WorkStatusActionSplit(),
        outputs: WorkStatusSessionOutputs = WorkStatusSessionOutputs()
    ) {
        self.sessionUID = sessionUID
        self.sessionIDShort = sessionIDShort
        self.source = source
        self.roleKey = roleKey
        self.roleLabelZh = roleLabelZh
        self.roleLabelEn = roleLabelEn
        self.modelID = modelID
        self.branch = branch
        self.summaryLabel = summaryLabel
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.cstDay = cstDay
        self.durationSec = max(0, durationSec)
        self.turnCount = max(0, turnCount)
        self.totalTokens = totalTokens
        self.skillsUsed = skillsUsed.filter { !$0.skill.isEmpty && !SkillsPseudoSkillGuard.isPseudoSkill($0.skill) }
        self.actionSplit = actionSplit
        self.outputs = outputs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rKey = (try? container.decode(String.self, forKey: .roleKey)) ?? "writer"
        let decodedSkills = ((try? container.decode([WorkStatusSessionSkillTouch].self, forKey: .skillsUsed)) ?? [])
            .filter { !$0.skill.isEmpty && !SkillsPseudoSkillGuard.isPseudoSkill($0.skill) }
        self.init(
            sessionUID: (try? container.decode(String.self, forKey: .sessionUID)) ?? "",
            sessionIDShort: (try? container.decode(String.self, forKey: .sessionIDShort)) ?? "00000000",
            source: (try? container.decode(String.self, forKey: .source)) ?? "copilot_cli",
            roleKey: rKey,
            roleLabelZh: (try? container.decode(String.self, forKey: .roleLabelZh)) ?? rKey,
            roleLabelEn: (try? container.decode(String.self, forKey: .roleLabelEn)) ?? rKey,
            modelID: try? container.decodeIfPresent(String.self, forKey: .modelID),
            branch: try? container.decodeIfPresent(String.self, forKey: .branch),
            summaryLabel: try? container.decodeIfPresent(String.self, forKey: .summaryLabel),
            startedAt: try? container.decodeIfPresent(String.self, forKey: .startedAt),
            endedAt: try? container.decodeIfPresent(String.self, forKey: .endedAt),
            cstDay: try? container.decodeIfPresent(String.self, forKey: .cstDay),
            durationSec: (try? container.decode(Double.self, forKey: .durationSec)) ?? 0,
            turnCount: (try? container.decode(Int.self, forKey: .turnCount)) ?? 0,
            totalTokens: (try? container.decode(UInt64.self, forKey: .totalTokens)) ?? 0,
            skillsUsed: decodedSkills,
            actionSplit: (try? container.decode(WorkStatusActionSplit.self, forKey: .actionSplit)) ?? WorkStatusActionSplit(),
            outputs: (try? container.decode(WorkStatusSessionOutputs.self, forKey: .outputs)) ?? WorkStatusSessionOutputs()
        )
    }
}

public struct WorkStatusGoalSkillWatermark: Codable, Sendable, Equatable, Identifiable {
    public let skill: String
    public let versionLabel: String
    public let watermarkState: String
    public let summaryZh: String
    public let summaryEn: String
    public let labelZh: String
    public let labelEn: String

    public var id: String { "\(skill):\(versionLabel):\(watermarkState)" }

    enum CodingKeys: String, CodingKey {
        case skill
        case versionLabel = "version_label"
        case watermarkState = "watermark_state"
        case summaryZh = "summary_zh"
        case summaryEn = "summary_en"
        case labelZh = "label_zh"
        case labelEn = "label_en"
    }

    public init(
        skill: String,
        versionLabel: String,
        watermarkState: String = "post_fix_clean",
        summaryZh: String? = nil,
        summaryEn: String? = nil,
        labelZh: String? = nil,
        labelEn: String? = nil
    ) {
        self.skill = skill
        self.versionLabel = versionLabel
        self.watermarkState = watermarkState
        let defaultZhState: String = {
            switch watermarkState {
            case "post_fix_recurring": return "新版仍复发"
            case "pre_fix_legacy": return "旧版修复前遗留"
            default: return "新版已收敛"
            }
        }()
        let defaultEnState: String = {
            switch watermarkState {
            case "post_fix_recurring": return "post-upgrade recurrence"
            case "pre_fix_legacy": return "pre-upgrade legacy"
            default: return "post-upgrade converged"
            }
        }()
        let resolvedSummaryZh = summaryZh ?? "\(versionLabel) \(defaultZhState)"
        let resolvedSummaryEn = summaryEn ?? "\(versionLabel) \(defaultEnState)"
        self.summaryZh = resolvedSummaryZh
        self.summaryEn = resolvedSummaryEn
        self.labelZh = labelZh ?? "\(skill) \(versionLabel) · \(defaultZhState)"
        self.labelEn = labelEn ?? "\(skill) \(versionLabel) · \(defaultEnState)"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let sk = (try? container.decode(String.self, forKey: .skill)) ?? ""
        let ver = (try? container.decode(String.self, forKey: .versionLabel)) ?? "当前版"
        let state = (try? container.decode(String.self, forKey: .watermarkState)) ?? "post_fix_clean"
        self.init(
            skill: sk,
            versionLabel: ver,
            watermarkState: state,
            summaryZh: try? container.decodeIfPresent(String.self, forKey: .summaryZh),
            summaryEn: try? container.decodeIfPresent(String.self, forKey: .summaryEn),
            labelZh: try? container.decodeIfPresent(String.self, forKey: .labelZh),
            labelEn: try? container.decodeIfPresent(String.self, forKey: .labelEn)
        )
    }
}

public struct WorkStatusRoleRelayItem: Codable, Sendable, Equatable, Identifiable {
    public let roleKey: String
    public let roleLabelZh: String
    public let roleLabelEn: String
    public let durationSec: Double
    public let sharePct: Double
    public let sessionCount: Int
    public let reworkCalls: Int

    public var id: String { roleKey }

    enum CodingKeys: String, CodingKey {
        case roleKey = "role_key"
        case roleLabelZh = "role_label_zh"
        case roleLabelEn = "role_label_en"
        case durationSec = "duration_sec"
        case sharePct = "share_pct"
        case sessionCount = "session_count"
        case reworkCalls = "rework_calls"
    }

    public init(
        roleKey: String,
        roleLabelZh: String = "",
        roleLabelEn: String = "",
        durationSec: Double = 0,
        sharePct: Double = 0,
        sessionCount: Int = 1,
        reworkCalls: Int = 0
    ) {
        self.roleKey = roleKey
        self.roleLabelZh = roleLabelZh.isEmpty ? roleKey : roleLabelZh
        self.roleLabelEn = roleLabelEn.isEmpty ? roleKey : roleLabelEn
        self.durationSec = clampFiniteDouble(durationSec, min: 0, max: 365.0 * 86_400.0)
        self.sharePct = clampFiniteDouble(sharePct, min: 0, max: 100)
        self.sessionCount = max(0, sessionCount)
        self.reworkCalls = max(0, reworkCalls)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rk = (try? container.decode(String.self, forKey: .roleKey)) ?? "writer"
        self.init(
            roleKey: rk,
            roleLabelZh: (try? container.decode(String.self, forKey: .roleLabelZh)) ?? rk,
            roleLabelEn: (try? container.decode(String.self, forKey: .roleLabelEn)) ?? rk,
            durationSec: (try? container.decode(Double.self, forKey: .durationSec)) ?? 0,
            sharePct: (try? container.decode(Double.self, forKey: .sharePct)) ?? 0,
            sessionCount: (try? container.decode(Int.self, forKey: .sessionCount)) ?? 1,
            reworkCalls: (try? container.decode(Int.self, forKey: .reworkCalls)) ?? 0
        )
    }
}

public struct WorkStatusTimeSeriesPoint: Codable, Sendable, Equatable, Identifiable {
    public let day: String
    public let goalsCompleted: Int
    public let firstPassRate: Double?
    public let medianGoalDurationSec: Double?
    public let spinReworkPct: Double
    public let sessionsCount: Int

    public var id: String { day }

    enum CodingKeys: String, CodingKey {
        case day
        case goalsCompleted = "goals_completed"
        case firstPassRate = "first_pass_rate"
        case medianGoalDurationSec = "median_goal_duration_sec"
        case spinReworkPct = "spin_rework_pct"
        case sessionsCount = "sessions_count"
    }

    public init(
        day: String,
        goalsCompleted: Int = 0,
        firstPassRate: Double? = nil,
        medianGoalDurationSec: Double? = nil,
        spinReworkPct: Double = 0,
        sessionsCount: Int = 0
    ) {
        self.day = day
        self.goalsCompleted = max(0, goalsCompleted)
        self.firstPassRate = clampOptionalPct(firstPassRate)
        self.medianGoalDurationSec = clampOptionalDuration(medianGoalDurationSec)
        self.spinReworkPct = clampFiniteDouble(spinReworkPct, min: 0, max: 100)
        self.sessionsCount = max(0, sessionsCount)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            day: (try? container.decode(String.self, forKey: .day)) ?? "",
            goalsCompleted: (try? container.decode(Int.self, forKey: .goalsCompleted)) ?? 0,
            firstPassRate: try? container.decodeIfPresent(Double.self, forKey: .firstPassRate),
            medianGoalDurationSec: try? container.decodeIfPresent(Double.self, forKey: .medianGoalDurationSec),
            spinReworkPct: (try? container.decode(Double.self, forKey: .spinReworkPct)) ?? 0,
            sessionsCount: (try? container.decode(Int.self, forKey: .sessionsCount)) ?? 0
        )
    }
}

public struct WorkStatusTrendSummary: Codable, Sendable, Equatable {
    public let firstPassRatePct: Double?
    public let firstPassDeltaPct: Double?
    public let medianGoalDurationSec: Double?
    public let medianDurationDeltaSec: Double?
    public let spinReworkPct: Double
    public let spinReworkDeltaPct: Double?

    enum CodingKeys: String, CodingKey {
        case firstPassRatePct = "first_pass_rate_pct"
        case firstPassDeltaPct = "first_pass_delta_pct"
        case medianGoalDurationSec = "median_goal_duration_sec"
        case medianDurationDeltaSec = "median_duration_delta_sec"
        case spinReworkPct = "spin_rework_pct"
        case spinReworkDeltaPct = "spin_rework_delta_pct"
    }

    public init(
        firstPassRatePct: Double? = nil,
        firstPassDeltaPct: Double? = nil,
        medianGoalDurationSec: Double? = nil,
        medianDurationDeltaSec: Double? = nil,
        spinReworkPct: Double = 0,
        spinReworkDeltaPct: Double? = nil
    ) {
        self.firstPassRatePct = clampOptionalPct(firstPassRatePct)
        self.firstPassDeltaPct = clampOptionalDeltaPct(firstPassDeltaPct)
        self.medianGoalDurationSec = clampOptionalDuration(medianGoalDurationSec)
        self.medianDurationDeltaSec = clampOptionalDuration(medianDurationDeltaSec, allowNegative: true)
        self.spinReworkPct = clampFiniteDouble(spinReworkPct, min: 0, max: 100)
        self.spinReworkDeltaPct = clampOptionalDeltaPct(spinReworkDeltaPct)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            firstPassRatePct: try? container.decodeIfPresent(Double.self, forKey: .firstPassRatePct),
            firstPassDeltaPct: try? container.decodeIfPresent(Double.self, forKey: .firstPassDeltaPct),
            medianGoalDurationSec: try? container.decodeIfPresent(Double.self, forKey: .medianGoalDurationSec),
            medianDurationDeltaSec: try? container.decodeIfPresent(Double.self, forKey: .medianDurationDeltaSec),
            spinReworkPct: (try? container.decode(Double.self, forKey: .spinReworkPct)) ?? 0,
            spinReworkDeltaPct: try? container.decodeIfPresent(Double.self, forKey: .spinReworkDeltaPct)
        )
    }
}

public struct WorkStatusSkillVersionCohort: Codable, Sendable, Equatable, Identifiable {
    public let cohortID: String
    public let skill: String
    public let previousVersion: String
    public let currentVersion: String
    public let watermarkSHA: String?
    public let beforeGoalsCount: Int
    public let afterGoalsCount: Int
    public let beforeFirstPassPct: Double?
    public let afterFirstPassPct: Double?
    public let firstPassDeltaPct: Double?
    public let beforeReworkPct: Double
    public let afterReworkPct: Double
    public let reworkDeltaPct: Double
    public let beforeMedianDurationSec: Double?
    public let afterMedianDurationSec: Double?
    public let postFixRecurrenceCount: Int
    public let beforeGoalIDs: [String]
    public let afterGoalIDs: [String]

    public var id: String { cohortID }

    enum CodingKeys: String, CodingKey {
        case cohortID = "cohort_id"
        case skill
        case previousVersion = "previous_version"
        case currentVersion = "current_version"
        case watermarkSHA = "watermark_sha"
        case beforeGoalsCount = "before_goals_count"
        case afterGoalsCount = "after_goals_count"
        case beforeFirstPassPct = "before_first_pass_pct"
        case afterFirstPassPct = "after_first_pass_pct"
        case firstPassDeltaPct = "first_pass_delta_pct"
        case beforeReworkPct = "before_rework_pct"
        case afterReworkPct = "after_rework_pct"
        case reworkDeltaPct = "rework_delta_pct"
        case beforeMedianDurationSec = "before_median_duration_sec"
        case afterMedianDurationSec = "after_median_duration_sec"
        case postFixRecurrenceCount = "post_fix_recurrence_count"
        case beforeGoalIDs = "before_goal_ids"
        case afterGoalIDs = "after_goal_ids"
    }

    public init(
        cohortID: String? = nil,
        skill: String,
        previousVersion: String = "升级前",
        currentVersion: String = "当前版",
        watermarkSHA: String? = nil,
        beforeGoalsCount: Int? = nil,
        afterGoalsCount: Int? = nil,
        beforeFirstPassPct: Double? = nil,
        afterFirstPassPct: Double? = nil,
        firstPassDeltaPct: Double? = nil,
        beforeReworkPct: Double = 0,
        afterReworkPct: Double = 0,
        reworkDeltaPct: Double? = nil,
        beforeMedianDurationSec: Double? = nil,
        afterMedianDurationSec: Double? = nil,
        postFixRecurrenceCount: Int = 0,
        beforeGoalIDs: [String] = [],
        afterGoalIDs: [String] = []
    ) {
        self.cohortID = cohortID ?? "\(skill):\(previousVersion)->\(currentVersion)"
        self.skill = skill
        self.previousVersion = previousVersion
        self.currentVersion = currentVersion
        self.watermarkSHA = watermarkSHA
        self.beforeGoalsCount = max(0, beforeGoalsCount ?? beforeGoalIDs.count)
        self.afterGoalsCount = max(0, afterGoalsCount ?? afterGoalIDs.count)
        let clampedBFP = clampOptionalPct(beforeFirstPassPct)
        let clampedAFP = clampOptionalPct(afterFirstPassPct)
        self.beforeFirstPassPct = clampedBFP
        self.afterFirstPassPct = clampedAFP
        let fallbackFPDelta = (clampedAFP != nil && clampedBFP != nil) ? ((clampedAFP ?? 0) - (clampedBFP ?? 0)) : nil
        self.firstPassDeltaPct = clampOptionalDeltaPct(firstPassDeltaPct ?? fallbackFPDelta)
        let clampedBRW = clampFiniteDouble(beforeReworkPct, min: 0, max: 100)
        let clampedARW = clampFiniteDouble(afterReworkPct, min: 0, max: 100)
        self.beforeReworkPct = clampedBRW
        self.afterReworkPct = clampedARW
        self.reworkDeltaPct = clampFiniteDouble(reworkDeltaPct ?? (clampedARW - clampedBRW), min: -100, max: 100)
        self.beforeMedianDurationSec = clampOptionalDuration(beforeMedianDurationSec)
        self.afterMedianDurationSec = clampOptionalDuration(afterMedianDurationSec)
        self.postFixRecurrenceCount = max(0, postFixRecurrenceCount)
        self.beforeGoalIDs = beforeGoalIDs
        self.afterGoalIDs = afterGoalIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let sk = (try? container.decode(String.self, forKey: .skill)) ?? ""
        let prevV = (try? container.decode(String.self, forKey: .previousVersion)) ?? "升级前"
        let currV = (try? container.decode(String.self, forKey: .currentVersion)) ?? "当前版"
        let bIDs = (try? container.decode([String].self, forKey: .beforeGoalIDs)) ?? []
        let aIDs = (try? container.decode([String].self, forKey: .afterGoalIDs)) ?? []
        self.init(
            cohortID: try? container.decodeIfPresent(String.self, forKey: .cohortID),
            skill: sk,
            previousVersion: prevV,
            currentVersion: currV,
            watermarkSHA: try? container.decodeIfPresent(String.self, forKey: .watermarkSHA),
            beforeGoalsCount: try? container.decodeIfPresent(Int.self, forKey: .beforeGoalsCount),
            afterGoalsCount: try? container.decodeIfPresent(Int.self, forKey: .afterGoalsCount),
            beforeFirstPassPct: try? container.decodeIfPresent(Double.self, forKey: .beforeFirstPassPct),
            afterFirstPassPct: try? container.decodeIfPresent(Double.self, forKey: .afterFirstPassPct),
            firstPassDeltaPct: try? container.decodeIfPresent(Double.self, forKey: .firstPassDeltaPct),
            beforeReworkPct: (try? container.decode(Double.self, forKey: .beforeReworkPct)) ?? 0,
            afterReworkPct: (try? container.decode(Double.self, forKey: .afterReworkPct)) ?? 0,
            reworkDeltaPct: try? container.decodeIfPresent(Double.self, forKey: .reworkDeltaPct),
            beforeMedianDurationSec: try? container.decodeIfPresent(Double.self, forKey: .beforeMedianDurationSec),
            afterMedianDurationSec: try? container.decodeIfPresent(Double.self, forKey: .afterMedianDurationSec),
            postFixRecurrenceCount: (try? container.decode(Int.self, forKey: .postFixRecurrenceCount)) ?? 0,
            beforeGoalIDs: bIDs,
            afterGoalIDs: aIDs
        )
    }
}

public struct WorkStatusRepoDeliveredGroup: Codable, Sendable, Equatable, Identifiable {
    public let repo: String
    public let goalsCount: Int
    public let prsCount: Int
    public let firstPassCount: Int
    public let firstPassRatePct: Double?
    public let totalDurationSec: Double
    public let medianDurationSec: Double?
    public let filesChangedCount: Int
    public let commitsCount: Int
    public let goalIDs: [String]

    public var id: String { repo }

    enum CodingKeys: String, CodingKey {
        case repo
        case goalsCount = "goals_count"
        case prsCount = "prs_count"
        case firstPassCount = "first_pass_count"
        case firstPassRatePct = "first_pass_rate_pct"
        case totalDurationSec = "total_duration_sec"
        case medianDurationSec = "median_duration_sec"
        case filesChangedCount = "files_changed_count"
        case commitsCount = "commits_count"
        case goalIDs = "goal_ids"
    }

    public init(
        repo: String,
        goalsCount: Int? = nil,
        prsCount: Int = 0,
        firstPassCount: Int = 0,
        firstPassRatePct: Double? = nil,
        totalDurationSec: Double = 0,
        medianDurationSec: Double? = nil,
        filesChangedCount: Int = 0,
        commitsCount: Int = 0,
        goalIDs: [String] = []
    ) {
        self.repo = repo.isEmpty ? "其他仓库" : repo
        self.goalsCount = max(0, goalsCount ?? goalIDs.count)
        self.prsCount = max(0, prsCount)
        self.firstPassCount = max(0, firstPassCount)
        self.firstPassRatePct = clampOptionalPct(firstPassRatePct)
        self.totalDurationSec = clampFiniteDouble(totalDurationSec, min: 0, max: 365.0 * 86_400.0)
        self.medianDurationSec = clampOptionalDuration(medianDurationSec)
        self.filesChangedCount = max(0, filesChangedCount)
        self.commitsCount = max(0, commitsCount)
        self.goalIDs = goalIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let ids = (try? container.decode([String].self, forKey: .goalIDs)) ?? []
        self.init(
            repo: (try? container.decode(String.self, forKey: .repo)) ?? "其他仓库",
            goalsCount: try? container.decodeIfPresent(Int.self, forKey: .goalsCount),
            prsCount: (try? container.decode(Int.self, forKey: .prsCount)) ?? 0,
            firstPassCount: (try? container.decode(Int.self, forKey: .firstPassCount)) ?? 0,
            firstPassRatePct: try? container.decodeIfPresent(Double.self, forKey: .firstPassRatePct),
            totalDurationSec: (try? container.decode(Double.self, forKey: .totalDurationSec)) ?? 0,
            medianDurationSec: try? container.decodeIfPresent(Double.self, forKey: .medianDurationSec),
            filesChangedCount: (try? container.decode(Int.self, forKey: .filesChangedCount)) ?? 0,
            commitsCount: (try? container.decode(Int.self, forKey: .commitsCount)) ?? 0,
            goalIDs: ids
        )
    }
}

public enum WorkStatusDerivationHelper {
    private static let roleOrder = ["m3", "m2", "m1", "explorer", "designer", "writer", "reviewer", "pr_monitor"]
    private static let activeStatuses: Set<String> = ["active", "in_progress", "in_review", "blocked", "planning", "accepting", "ready"]
    private static let doneStatuses: Set<String> = ["done", "merged", "completed"]
    private static let activeStaleWindowSec: TimeInterval = 48.0 * 3600.0
    private static let severeSpinMinCalls: Int = 3
    private static let severeSpinMinPct: Double = 15.0

    public static func parseActivityTimestamp(_ raw: String?, endOfDayCST: Bool = false) -> Date? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var normalized = trimmed
        if trimmed.count == 10, trimmed.split(separator: "-").count == 3 {
            normalized = endOfDayCST ? "\(trimmed)T23:59:59+08:00" : "\(trimmed)T00:00:00+08:00"
        }
        let frac = ISO8601DateFormatter()
        frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = frac.date(from: normalized) {
            return parsed
        }
        let std = ISO8601DateFormatter()
        std.formatOptions = [.withInternetDateTime]
        return std.date(from: normalized)
    }

    public static func isWithinActiveHorizon(
        latestActivityAt: String?,
        referenceDate: Date?
    ) -> Bool {
        guard let referenceDate,
              let activityDate = parseActivityTimestamp(latestActivityAt, endOfDayCST: false) else {
            return true
        }
        return referenceDate.timeIntervalSince(activityDate) <= activeStaleWindowSec
    }

    public static func deriveRoleRelay(from sessions: [WorkStatusSessionReceipt]) -> [WorkStatusRoleRelayItem] {
        guard !sessions.isEmpty else { return [] }
        struct RoleBucket {
            var zh: String
            var en: String
            var dur: Double = 0
            var count: Int = 0
            var rework: Int = 0
        }
        var byRole: [String: RoleBucket] = [:]
        var totalDur = 0.0
        for sess in sessions {
            let rk = sess.roleKey.lowercased()
            totalDur += sess.durationSec
            var cur = byRole[rk] ?? RoleBucket(zh: sess.roleLabelZh, en: sess.roleLabelEn)
            cur.dur += sess.durationSec
            cur.count += 1
            cur.rework += sess.actionSplit.spinReworkCalls
            byRole[rk] = cur
        }
        let orderedKeys = byRole.keys.sorted { lhs, rhs in
            let li = roleOrder.firstIndex(of: lhs) ?? 99
            let ri = roleOrder.firstIndex(of: rhs) ?? 99
            return li != ri ? li < ri : lhs < rhs
        }
        let totalSess = max(1, sessions.count)
        var runningPct = 0.0
        var out: [WorkStatusRoleRelayItem] = []
        for (idx, rk) in orderedKeys.enumerated() {
            guard let item = byRole[rk] else { continue }
            let pct: Double
            if idx == orderedKeys.count - 1 {
                pct = max(0, ((100.0 - runningPct) * 10).rounded() / 10)
            } else if totalDur > 0 {
                pct = ((100.0 * item.dur / totalDur) * 10).rounded() / 10
                runningPct += pct
            } else {
                pct = ((100.0 * Double(item.count) / Double(totalSess)) * 10).rounded() / 10
                runningPct += pct
            }
            out.append(WorkStatusRoleRelayItem(
                roleKey: rk,
                roleLabelZh: item.zh,
                roleLabelEn: item.en,
                durationSec: (item.dur * 10).rounded() / 10,
                sharePct: pct,
                sessionCount: item.count,
                reworkCalls: item.rework
            ))
        }
        return out
    }

    public static func deriveFocusBucket(
        isUnassigned: Bool,
        status: String,
        latestActivityAt: String? = nil,
        referenceDate: Date? = nil,
        reviewRoundBadge: String?,
        actionSplit: WorkStatusActionSplit,
        aiSignals: [WorkStatusAISignal],
        skillWatermarks: [WorkStatusGoalSkillWatermark]
    ) -> (bucket: String, isAnomaly: Bool) {
        _ = aiSignals
        if isUnassigned { return ("unassigned_daily", false) }
        let norm = status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if norm == "blocked" {
            return ("active_or_blocked", true)
        }
        let isActiveLike = activeStatuses.contains(norm)
            || (!doneStatuses.contains(norm) && !["cancelled", "canceled", "daily"].contains(norm))
        if isActiveLike && isWithinActiveHorizon(latestActivityAt: latestActivityAt, referenceDate: referenceDate) {
            return ("active_or_blocked", true)
        }
        let hasPostRecurring = skillWatermarks.contains { $0.watermarkState == "post_fix_recurring" }
        let badge = reviewRoundBadge?.uppercased()
        let isSevereRework = badge == "R3+"
            || (actionSplit.spinReworkCalls >= severeSpinMinCalls && actionSplit.spinReworkPct >= severeSpinMinPct)
        if hasPostRecurring || isSevereRework {
            return ("post_fix_collision", true)
        }
        return ("steady_delivered", false)
    }

    public static func medianValue(_ values: [Double]) -> Double? {
        let sorted = values.filter { $0 > 0 }.sorted()
        guard !sorted.isEmpty else { return nil }
        let mid = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (((sorted[mid - 1] + sorted[mid]) / 2.0) * 10).rounded() / 10
        }
        return (sorted[mid] * 10).rounded() / 10
    }

    public static func cleanRepoDisplay(_ raw: String?) -> String {
        guard let raw else { return "其他仓库" }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "其他仓库" }
        if let last = trimmed.split(separator: "/").last, !last.isEmpty {
            return String(last)
        }
        return trimmed
    }

    public static func deriveRepoDeliveredGroups(from goals: [WorkStatusGoalRow]) -> [WorkStatusRepoDeliveredGroup] {
        var grouped: [String: [WorkStatusGoalRow]] = [:]
        for goal in goals where goal.focusBucket == "steady_delivered" {
            let repoName = cleanRepoDisplay(goal.repo)
            grouped[repoName, default: []].append(goal)
        }
        let out = grouped.map { repoName, gList -> WorkStatusRepoDeliveredGroup in
            let prs = Set(gList.compactMap(\.outputs.prNumber))
            let evalG = gList.filter { $0.reviewRoundBadge != nil }
            let fpCnt = evalG.filter(\.isFirstPassReview).count
            let fpPct = evalG.isEmpty ? nil : ((100.0 * Double(fpCnt) / Double(evalG.count)) * 10).rounded() / 10
            let totalDur = (gList.reduce(0.0) { $0 + $1.durationSec } * 10).rounded() / 10
            return WorkStatusRepoDeliveredGroup(
                repo: repoName,
                goalsCount: gList.count,
                prsCount: prs.count,
                firstPassCount: fpCnt,
                firstPassRatePct: fpPct,
                totalDurationSec: totalDur,
                medianDurationSec: medianValue(gList.map(\.durationSec)),
                filesChangedCount: gList.reduce(0) { $0 + $1.outputs.filesChangedCount },
                commitsCount: gList.reduce(0) { $0 + $1.outputs.commitsCount },
                goalIDs: gList.map(\.goalID)
            )
        }
        return out.sorted {
            if $0.goalsCount != $1.goalsCount { return $0.goalsCount > $1.goalsCount }
            if $0.totalDurationSec != $1.totalDurationSec { return $0.totalDurationSec > $1.totalDurationSec }
            return $0.repo < $1.repo
        }
    }

    public static func deriveTimeSeriesAndSummary(from goals: [WorkStatusGoalRow]) -> ([WorkStatusTimeSeriesPoint], WorkStatusTrendSummary) {
        var dayGoals: [String: [WorkStatusGoalRow]] = [:]
        var daySessions: [String: (sessions: Int, totalCalls: Int, swCalls: Int)] = [:]
        let assigned = goals.filter { !$0.isUnassignedBucket }

        for goal in goals {
            for sess in goal.sessions {
                let day = sess.cstDay ?? goal.latestActivityAt.map { String($0.prefix(10)) } ?? ""
                guard !day.isEmpty else { continue }
                var cur = daySessions[day] ?? (0, 0, 0)
                cur.sessions += 1
                cur.totalCalls += sess.actionSplit.totalCalls
                cur.swCalls += sess.actionSplit.spinReworkCalls
                daySessions[day] = cur
            }
            if !goal.isUnassignedBucket {
                let gDay = goal.latestActivityAt.map { String($0.prefix(10)) } ?? goal.sessions.compactMap(\.cstDay).max() ?? ""
                if !gDay.isEmpty {
                    dayGoals[gDay, default: []].append(goal)
                    if daySessions[gDay] == nil {
                        daySessions[gDay] = (goal.outputs.sessionCount, goal.actionSplit.totalCalls, goal.actionSplit.spinReworkCalls)
                    }
                }
            }
        }

        let allDays = daySessions.keys.sorted()
        let series: [WorkStatusTimeSeriesPoint] = allDays.map { day in
            let sb = daySessions[day] ?? (0, 0, 0)
            let gList = dayGoals[day] ?? []
            let evalG = gList.filter { $0.reviewRoundBadge != nil }
            let fpRate = evalG.isEmpty ? nil : ((100.0 * Double(evalG.filter(\.isFirstPassReview).count) / Double(evalG.count)) * 10).rounded() / 10
            let spinPct = sb.totalCalls > 0 ? ((100.0 * Double(sb.swCalls) / Double(sb.totalCalls)) * 10).rounded() / 10 : 0.0
            return WorkStatusTimeSeriesPoint(
                day: day,
                goalsCompleted: gList.count,
                firstPassRate: fpRate,
                medianGoalDurationSec: medianValue(gList.map(\.durationSec)),
                spinReworkPct: spinPct,
                sessionsCount: sb.sessions
            )
        }

        let evalAll = assigned.filter { $0.reviewRoundBadge != nil }
        let overallFP = evalAll.isEmpty ? nil : ((100.0 * Double(evalAll.filter(\.isFirstPassReview).count) / Double(evalAll.count)) * 10).rounded() / 10
        let overallMed = medianValue(assigned.map(\.durationSec))
        let totCalls = daySessions.values.reduce(0) { $0 + $1.totalCalls }
        let swCalls = daySessions.values.reduce(0) { $0 + $1.swCalls }
        let overallSpin = totCalls > 0 ? ((100.0 * Double(swCalls) / Double(totCalls)) * 10).rounded() / 10 : 0.0

        var fpDelta: Double?
        var durDelta: Double?
        var spinDelta: Double?
        if allDays.count >= 2 {
            let mid = allDays.count / 2
            let earlyDays = Set(allDays.prefix(mid))
            let lateDays = Set(allDays.suffix(allDays.count - mid))
            let earlyG = earlyDays.flatMap { dayGoals[$0] ?? [] }
            let lateG = lateDays.flatMap { dayGoals[$0] ?? [] }
            let eEval = earlyG.filter { $0.reviewRoundBadge != nil }
            let lEval = lateG.filter { $0.reviewRoundBadge != nil }
            if !eEval.isEmpty && !lEval.isEmpty {
                let eFP = 100.0 * Double(eEval.filter(\.isFirstPassReview).count) / Double(eEval.count)
                let lFP = 100.0 * Double(lEval.filter(\.isFirstPassReview).count) / Double(lEval.count)
                fpDelta = ((lFP - eFP) * 10).rounded() / 10
            }
            if let eMed = medianValue(earlyG.map(\.durationSec)), let lMed = medianValue(lateG.map(\.durationSec)) {
                durDelta = ((lMed - eMed) * 10).rounded() / 10
            }
            let eTot = earlyDays.reduce(0) { $0 + (daySessions[$1]?.totalCalls ?? 0) }
            let eSW = earlyDays.reduce(0) { $0 + (daySessions[$1]?.swCalls ?? 0) }
            let lTot = lateDays.reduce(0) { $0 + (daySessions[$1]?.totalCalls ?? 0) }
            let lSW = lateDays.reduce(0) { $0 + (daySessions[$1]?.swCalls ?? 0) }
            if eTot > 0 && lTot > 0 {
                spinDelta = (((100.0 * Double(lSW) / Double(lTot)) - (100.0 * Double(eSW) / Double(eTot))) * 10).rounded() / 10
            }
        }

        let summary = WorkStatusTrendSummary(
            firstPassRatePct: overallFP,
            firstPassDeltaPct: fpDelta,
            medianGoalDurationSec: overallMed,
            medianDurationDeltaSec: durDelta,
            spinReworkPct: overallSpin,
            spinReworkDeltaPct: spinDelta
        )
        return (series, summary)
    }

    public static func deduplicateGoals(_ goals: [WorkStatusGoalRow]) -> [WorkStatusGoalRow] {
        var seen: Set<String> = []
        var unique: [WorkStatusGoalRow] = []
        for goal in goals where seen.insert(goal.goalID).inserted {
            unique.append(goal)
        }
        return unique
    }

    public static func deduplicateCohorts(_ cohorts: [WorkStatusSkillVersionCohort]) -> [WorkStatusSkillVersionCohort] {
        var seen: Set<String> = []
        var unique: [WorkStatusSkillVersionCohort] = []
        for cohort in cohorts where !cohort.skill.isEmpty && !SkillsPseudoSkillGuard.isPseudoSkill(cohort.skill) {
            if seen.insert(cohort.cohortID).inserted {
                unique.append(cohort)
            }
        }
        return unique
    }

    public static func deduplicateRepoGroups(_ groups: [WorkStatusRepoDeliveredGroup]) -> [WorkStatusRepoDeliveredGroup] {
        var seen: Set<String> = []
        var unique: [WorkStatusRepoDeliveredGroup] = []
        for group in groups where seen.insert(group.repo).inserted {
            unique.append(group)
        }
        return unique
    }
}

public struct WorkStatusGoalRow: Codable, Sendable, Equatable, Identifiable {
    public let goalID: String
    public let title: String
    public let isUnassignedBucket: Bool
    public let repo: String?
    public let status: String
    public let reviewRoundBadge: String?
    public let latestActivityAt: String?
    public let durationSec: Double
    public let turnCount: Int
    public let totalTokens: UInt64
    public let skillsUsed: [WorkStatusGoalSkillTouch]
    public let skillWatermarks: [WorkStatusGoalSkillWatermark]
    public let roleRelay: [WorkStatusRoleRelayItem]
    public let focusBucket: String
    public let isFocusAnomaly: Bool
    public let actionSplit: WorkStatusActionSplit
    public let outputs: WorkStatusGoalOutputs
    public let aiSignals: [WorkStatusAISignal]
    public let sessions: [WorkStatusSessionReceipt]

    public var id: String { goalID }

    enum CodingKeys: String, CodingKey {
        case goalID = "goal_id"
        case title
        case isUnassignedBucket = "is_unassigned_bucket"
        case repo
        case status
        case reviewRoundBadge = "review_round_badge"
        case latestActivityAt = "latest_activity_at"
        case durationSec = "duration_sec"
        case turnCount = "turn_count"
        case totalTokens = "total_tokens"
        case skillsUsed = "skills_used"
        case skillWatermarks = "skill_watermarks"
        case roleRelay = "role_relay"
        case focusBucket = "focus_bucket"
        case isFocusAnomaly = "is_focus_anomaly"
        case actionSplit = "action_split"
        case outputs
        case aiSignals = "ai_signals"
        case sessions
    }

    public init(
        goalID: String,
        title: String,
        isUnassignedBucket: Bool = false,
        repo: String? = nil,
        status: String = "active",
        reviewRoundBadge: String? = nil,
        latestActivityAt: String? = nil,
        durationSec: Double = 0,
        turnCount: Int = 0,
        totalTokens: UInt64 = 0,
        skillsUsed: [WorkStatusGoalSkillTouch] = [],
        skillWatermarks: [WorkStatusGoalSkillWatermark] = [],
        roleRelay: [WorkStatusRoleRelayItem]? = nil,
        focusBucket: String? = nil,
        isFocusAnomaly: Bool? = nil,
        actionSplit: WorkStatusActionSplit = WorkStatusActionSplit(),
        outputs: WorkStatusGoalOutputs? = nil,
        aiSignals: [WorkStatusAISignal] = [],
        sessions: [WorkStatusSessionReceipt] = []
    ) {
        self.goalID = goalID
        self.title = title
        self.isUnassignedBucket = isUnassignedBucket
        self.repo = repo
        self.status = status
        self.reviewRoundBadge = reviewRoundBadge
        self.latestActivityAt = latestActivityAt
        self.durationSec = clampFiniteDouble(durationSec, min: 0, max: 365.0 * 86_400.0)
        self.turnCount = max(0, turnCount)
        self.totalTokens = totalTokens
        self.skillsUsed = skillsUsed.filter { !$0.skill.isEmpty && !SkillsPseudoSkillGuard.isPseudoSkill($0.skill) }
        let cleanedWatermarks = skillWatermarks.filter { !$0.skill.isEmpty && !SkillsPseudoSkillGuard.isPseudoSkill($0.skill) }
        self.skillWatermarks = cleanedWatermarks
        if let roleRelay, !roleRelay.isEmpty {
            self.roleRelay = roleRelay
        } else {
            self.roleRelay = WorkStatusDerivationHelper.deriveRoleRelay(from: sessions)
        }
        let derivedFocus = WorkStatusDerivationHelper.deriveFocusBucket(
            isUnassigned: isUnassignedBucket,
            status: status,
            latestActivityAt: latestActivityAt,
            reviewRoundBadge: reviewRoundBadge,
            actionSplit: actionSplit,
            aiSignals: aiSignals,
            skillWatermarks: cleanedWatermarks
        )
        let resolvedBucket = focusBucket ?? derivedFocus.bucket
        self.focusBucket = resolvedBucket
        self.isFocusAnomaly = isFocusAnomaly ?? (resolvedBucket == "active_or_blocked" || resolvedBucket == "post_fix_collision")
        self.actionSplit = actionSplit
        self.outputs = outputs ?? WorkStatusGoalOutputs(sessionCount: sessions.count)
        self.aiSignals = aiSignals
        self.sessions = sessions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let gid = (try? container.decode(String.self, forKey: .goalID)) ?? "unassigned-daily"
        let isUnassigned = (try? container.decode(Bool.self, forKey: .isUnassignedBucket)) ?? (gid == "unassigned-daily")
        let decodedSessions = (try? container.decode([WorkStatusSessionReceipt].self, forKey: .sessions)) ?? []
        let decodedSkills = ((try? container.decode([WorkStatusGoalSkillTouch].self, forKey: .skillsUsed)) ?? [])
            .filter { !$0.skill.isEmpty && !SkillsPseudoSkillGuard.isPseudoSkill($0.skill) }
        let decodedWatermarks = ((try? container.decode([WorkStatusGoalSkillWatermark].self, forKey: .skillWatermarks)) ?? [])
            .filter { !$0.skill.isEmpty && !SkillsPseudoSkillGuard.isPseudoSkill($0.skill) }
        let decodedRelay = try? container.decodeIfPresent([WorkStatusRoleRelayItem].self, forKey: .roleRelay)
        self.init(
            goalID: gid,
            title: (try? container.decode(String.self, forKey: .title)) ?? gid,
            isUnassignedBucket: isUnassigned,
            repo: try? container.decodeIfPresent(String.self, forKey: .repo),
            status: (try? container.decode(String.self, forKey: .status)) ?? (isUnassigned ? "daily" : "active"),
            reviewRoundBadge: try? container.decodeIfPresent(String.self, forKey: .reviewRoundBadge),
            latestActivityAt: try? container.decodeIfPresent(String.self, forKey: .latestActivityAt),
            durationSec: (try? container.decode(Double.self, forKey: .durationSec)) ?? 0,
            turnCount: (try? container.decode(Int.self, forKey: .turnCount)) ?? 0,
            totalTokens: (try? container.decode(UInt64.self, forKey: .totalTokens)) ?? 0,
            skillsUsed: decodedSkills,
            skillWatermarks: decodedWatermarks,
            roleRelay: decodedRelay,
            focusBucket: try? container.decodeIfPresent(String.self, forKey: .focusBucket),
            isFocusAnomaly: try? container.decodeIfPresent(Bool.self, forKey: .isFocusAnomaly),
            actionSplit: (try? container.decode(WorkStatusActionSplit.self, forKey: .actionSplit)) ?? WorkStatusActionSplit(),
            outputs: (try? container.decode(WorkStatusGoalOutputs.self, forKey: .outputs))
                ?? WorkStatusGoalOutputs(sessionCount: decodedSessions.count),
            aiSignals: (try? container.decode([WorkStatusAISignal].self, forKey: .aiSignals)) ?? [],
            sessions: decodedSessions
        )
    }
}

public struct CapabilityCanonicalGlobalLayer: Codable, Sendable, Equatable {
    public let status: String
    public let count: Int?
    public let syncedCount: Int?

    enum CodingKeys: String, CodingKey {
        case status
        case collectionStatus = "collection_status"
        case count
        case syncedCount = "synced_count"
        case skills
    }

    private struct RawSkillSync: Decodable {
        let cliMirrorSynced: Bool?
        enum CodingKeys: String, CodingKey {
            case cliMirrorSynced = "cli_mirror_synced"
        }
    }

    public init(status: String = "unavailable", count: Int? = nil, syncedCount: Int? = nil) {
        self.status = status
        let available = ["observed", "stale", "partial"].contains(status)
        self.count = available ? count.flatMap { $0 >= 0 ? $0 : nil } : nil
        self.syncedCount = available ? syncedCount.flatMap { $0 >= 0 ? $0 : nil } : nil
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let resolvedStatus = (try? container.decodeIfPresent(String.self, forKey: .status))
            ?? (try? container.decodeIfPresent(String.self, forKey: .collectionStatus))
            ?? "unavailable"
        let available = ["observed", "stale", "partial"].contains(resolvedStatus)
        let decodedCount = available ? (try? container.decodeIfPresent(Int.self, forKey: .count)).flatMap({ $0 >= 0 ? $0 : nil }) : nil
        var decodedSynced = available ? (try? container.decodeIfPresent(Int.self, forKey: .syncedCount)).flatMap({ $0 >= 0 ? $0 : nil }) : nil
        if decodedSynced == nil, available, let decodedCount,
           let rawSkills = try? container.decodeIfPresent([RawSkillSync].self, forKey: .skills),
           rawSkills.count == decodedCount,
           rawSkills.allSatisfy({ $0.cliMirrorSynced != nil }) {
            decodedSynced = rawSkills.filter { $0.cliMirrorSynced == true }.count
        }
        self.init(status: resolvedStatus, count: decodedCount, syncedCount: decodedSynced)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(count, forKey: .count)
        try container.encodeIfPresent(syncedCount, forKey: .syncedCount)
    }
}

public struct CapabilityRepoLocalLayer: Codable, Sendable, Equatable {
    public let status: String
    public let count: Int?
    public let scannedRepoCount: Int?

    enum CodingKeys: String, CodingKey {
        case status
        case collectionStatus = "collection_status"
        case count
        case scannedRepoCount = "scanned_repo_count"
    }

    public init(status: String = "unavailable", count: Int? = nil, scannedRepoCount: Int? = nil) {
        self.status = status
        let available = ["observed", "stale", "partial"].contains(status)
        self.count = available ? count.flatMap { $0 >= 0 ? $0 : nil } : nil
        self.scannedRepoCount = available ? scannedRepoCount.flatMap { $0 >= 0 ? $0 : nil } : nil
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let resolvedStatus = (try? container.decodeIfPresent(String.self, forKey: .status))
            ?? (try? container.decodeIfPresent(String.self, forKey: .collectionStatus))
            ?? "unavailable"
        let rawCount = try? container.decodeIfPresent(Int.self, forKey: .count)
        let rawRepos = try? container.decodeIfPresent(Int.self, forKey: .scannedRepoCount)
        self.init(status: resolvedStatus, count: rawCount, scannedRepoCount: rawRepos)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(count, forKey: .count)
        try container.encodeIfPresent(scannedRepoCount, forKey: .scannedRepoCount)
    }
}

public struct CapabilityWorkJobLayer: Codable, Sendable, Equatable {
    public let status: String
    public let count: Int?
    public let reason: String?

    enum CodingKeys: String, CodingKey {
        case status
        case collectionStatus = "collection_status"
        case count
        case reason
    }

    public init(status: String = "unavailable", count: Int? = nil, reason: String? = nil) {
        self.status = status
        let available = ["observed", "stale", "partial"].contains(status)
        self.count = available ? count.flatMap { $0 >= 0 ? $0 : nil } : nil
        self.reason = CapabilityRadarTextScrubber.scrubPaths(reason)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let resolvedStatus = (try? container.decodeIfPresent(String.self, forKey: .status))
            ?? (try? container.decodeIfPresent(String.self, forKey: .collectionStatus))
            ?? "unavailable"
        let rawCount = try? container.decodeIfPresent(Int.self, forKey: .count)
        let rawReason = try? container.decodeIfPresent(String.self, forKey: .reason)
        self.init(status: resolvedStatus, count: rawCount, reason: rawReason)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(count, forKey: .count)
        try container.encodeIfPresent(reason, forKey: .reason)
    }
}

public struct CapabilityHostManagedLayer: Codable, Sendable, Equatable {
    public let status: String
    public let count: Int?

    enum CodingKeys: String, CodingKey {
        case status
        case collectionStatus = "collection_status"
        case count
    }

    public init(status: String = "unavailable", count: Int? = nil) {
        self.status = status
        let available = ["observed", "stale", "partial"].contains(status)
        self.count = available ? count.flatMap { $0 >= 0 ? $0 : nil } : nil
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let resolvedStatus = (try? container.decodeIfPresent(String.self, forKey: .status))
            ?? (try? container.decodeIfPresent(String.self, forKey: .collectionStatus))
            ?? "unavailable"
        let rawCount = try? container.decodeIfPresent(Int.self, forKey: .count)
        self.init(status: resolvedStatus, count: rawCount)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(count, forKey: .count)
    }
}

public struct CapabilityLinkedToolsLayer: Codable, Sendable, Equatable {
    public let status: String
    public let repoCount: Int?
    public let noteCount: Int?

    enum CodingKeys: String, CodingKey {
        case status
        case collectionStatus = "collection_status"
        case repoCount = "repo_count"
        case noteCount = "note_count"
    }

    public init(status: String = "unavailable", repoCount: Int? = nil, noteCount: Int? = nil) {
        self.status = status
        let available = ["observed", "stale", "partial"].contains(status)
        self.repoCount = available ? repoCount.flatMap { $0 >= 0 ? $0 : nil } : nil
        self.noteCount = available ? noteCount.flatMap { $0 >= 0 ? $0 : nil } : nil
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let resolvedStatus = (try? container.decodeIfPresent(String.self, forKey: .status))
            ?? (try? container.decodeIfPresent(String.self, forKey: .collectionStatus))
            ?? "unavailable"
        let rawRepos = try? container.decodeIfPresent(Int.self, forKey: .repoCount)
        let rawNotes = try? container.decodeIfPresent(Int.self, forKey: .noteCount)
        self.init(status: resolvedStatus, repoCount: rawRepos, noteCount: rawNotes)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(repoCount, forKey: .repoCount)
        try container.encodeIfPresent(noteCount, forKey: .noteCount)
    }
}

public struct CapabilityInventoryLayers: Codable, Sendable, Equatable {
    public let canonicalGlobal: CapabilityCanonicalGlobalLayer
    public let repoLocal: CapabilityRepoLocalLayer
    public let workJob: CapabilityWorkJobLayer
    public let hostManaged: CapabilityHostManagedLayer
    public let linkedCollectedTools: CapabilityLinkedToolsLayer

    enum CodingKeys: String, CodingKey {
        case canonicalGlobal = "canonical_global"
        case repoLocal = "repo_local"
        case workJob = "work_job"
        case hostManaged = "host_managed"
        case linkedCollectedTools = "linked_collected_tools"
        case rawCanonical = "layer1_canonical_skills"
        case rawRepoLocal = "layer2_repo_local_skills"
        case rawWorkJob = "layer3_work_job_skills"
        case rawHostManaged = "layer4_host_managed_skills"
    }

    public init(
        canonicalGlobal: CapabilityCanonicalGlobalLayer = CapabilityCanonicalGlobalLayer(),
        repoLocal: CapabilityRepoLocalLayer = CapabilityRepoLocalLayer(),
        workJob: CapabilityWorkJobLayer = CapabilityWorkJobLayer(),
        hostManaged: CapabilityHostManagedLayer = CapabilityHostManagedLayer(),
        linkedCollectedTools: CapabilityLinkedToolsLayer = CapabilityLinkedToolsLayer()
    ) {
        self.canonicalGlobal = canonicalGlobal
        self.repoLocal = repoLocal
        self.workJob = workJob
        self.hostManaged = hostManaged
        self.linkedCollectedTools = linkedCollectedTools
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.canonicalGlobal = (try? container.decodeIfPresent(CapabilityCanonicalGlobalLayer.self, forKey: .canonicalGlobal))
            ?? (try? container.decodeIfPresent(CapabilityCanonicalGlobalLayer.self, forKey: .rawCanonical))
            ?? CapabilityCanonicalGlobalLayer()
        self.repoLocal = (try? container.decodeIfPresent(CapabilityRepoLocalLayer.self, forKey: .repoLocal))
            ?? (try? container.decodeIfPresent(CapabilityRepoLocalLayer.self, forKey: .rawRepoLocal))
            ?? CapabilityRepoLocalLayer()
        self.workJob = (try? container.decodeIfPresent(CapabilityWorkJobLayer.self, forKey: .workJob))
            ?? (try? container.decodeIfPresent(CapabilityWorkJobLayer.self, forKey: .rawWorkJob))
            ?? CapabilityWorkJobLayer()
        self.hostManaged = (try? container.decodeIfPresent(CapabilityHostManagedLayer.self, forKey: .hostManaged))
            ?? (try? container.decodeIfPresent(CapabilityHostManagedLayer.self, forKey: .rawHostManaged))
            ?? CapabilityHostManagedLayer()
        self.linkedCollectedTools = (try? container.decodeIfPresent(CapabilityLinkedToolsLayer.self, forKey: .linkedCollectedTools))
            ?? CapabilityLinkedToolsLayer()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(canonicalGlobal, forKey: .canonicalGlobal)
        try container.encode(repoLocal, forKey: .repoLocal)
        try container.encode(workJob, forKey: .workJob)
        try container.encode(hostManaged, forKey: .hostManaged)
        try container.encode(linkedCollectedTools, forKey: .linkedCollectedTools)
    }
}

public struct CapabilityBrokenEdge: Codable, Sendable, Equatable, Identifiable {
    public let edgeID: String
    public let edgeSpec: String
    public let ownedPaths: String
    public let acceptanceGate: String
    public let probeStatus: String

    public var id: String { edgeID.isEmpty ? edgeSpec : edgeID }

    enum CodingKeys: String, CodingKey {
        case edgeID = "edge_id"
        case edgeSpec = "edge_spec"
        case ownedPaths = "owned_paths"
        case acceptanceGate = "acceptance_gate"
        case probeStatus = "probe_status"
    }

    public init(
        edgeID: String = "",
        edgeSpec: String = "",
        ownedPaths: String = "",
        acceptanceGate: String = "",
        probeStatus: String = "open"
    ) {
        self.edgeID = CapabilityRadarTextScrubber.scrubDisplayText(edgeID)
        self.edgeSpec = CapabilityRadarTextScrubber.scrubDisplayText(edgeSpec)
        self.ownedPaths = CapabilityRadarTextScrubber.scrubDisplayText(ownedPaths)
        self.acceptanceGate = CapabilityRadarTextScrubber.scrubDisplayText(acceptanceGate)
        self.probeStatus = CapabilityRadarTextScrubber.scrubDisplayText(probeStatus)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            edgeID: (try? container.decodeIfPresent(String.self, forKey: .edgeID)) ?? "",
            edgeSpec: (try? container.decodeIfPresent(String.self, forKey: .edgeSpec)) ?? "",
            ownedPaths: (try? container.decodeIfPresent(String.self, forKey: .ownedPaths)) ?? "",
            acceptanceGate: (try? container.decodeIfPresent(String.self, forKey: .acceptanceGate)) ?? "",
            probeStatus: (try? container.decodeIfPresent(String.self, forKey: .probeStatus)) ?? "open"
        )
    }
}

public struct CapabilityWorkflowReadiness: Codable, Sendable, Equatable {
    public let status: String
    public let totalNodes: Int?
    public let greenNodes: Int?
    public let yellowNodes: Int?
    public let orangeNodes: Int?
    public let redNodes: Int?
    public let closedLoopNodes: Int?
    public let partialNodes: Int?
    public let unmappedStubNodes: Int?
    public let brokenEdgesTotal: Int?
    public let brokenEdgesOpen: Int?
    public let brokenEdges: [CapabilityBrokenEdge]
    public let subWorkflowsTotal: Int?
    public let loopsTotal: Int?
    public let loopsBacklog: Int?
    public let topicsCount: Int?
    public let topicsCovered: Int?
    public let topicsWorkflowOnly: Int?
    public let topicsGap: Int?

    enum CodingKeys: String, CodingKey {
        case status
        case totalNodes = "total_nodes"
        case byLamp = "by_lamp"
        case byReadiness = "by_readiness"
        case brokenEdgesTotal = "broken_edges_total"
        case brokenEdgesOpen = "broken_edges_open"
        case brokenEdges = "broken_edges"
        case subWorkflowsTotal = "sub_workflows_total"
        case loopsTotal = "loops_total"
        case loopsBacklog = "loops_backlog"
        case topicsCount = "topics_count"
        case topicsByCoverage = "topics_by_coverage"
    }

    private struct LampCounts: Codable {
        let green: Int?
        let yellow: Int?
        let orange: Int?
        let red: Int?
    }

    private struct ReadinessCounts: Codable {
        let closedLoop: Int?
        let partial: Int?
        let unmappedStub: Int?
        enum CodingKeys: String, CodingKey {
            case closedLoop = "closed_loop"
            case partial
            case unmappedStub = "unmapped_stub"
        }
    }

    private struct TopicCoverageCounts: Codable {
        let covered: Int?
        let workflowOnly: Int?
        let gap: Int?
        enum CodingKeys: String, CodingKey {
            case covered
            case workflowOnly = "workflow_only"
            case gap
        }
    }

    public init(
        status: String = "unavailable",
        totalNodes: Int? = nil,
        greenNodes: Int? = nil,
        yellowNodes: Int? = nil,
        orangeNodes: Int? = nil,
        redNodes: Int? = nil,
        closedLoopNodes: Int? = nil,
        partialNodes: Int? = nil,
        unmappedStubNodes: Int? = nil,
        brokenEdgesTotal: Int? = nil,
        brokenEdgesOpen: Int? = nil,
        brokenEdges: [CapabilityBrokenEdge] = [],
        subWorkflowsTotal: Int? = nil,
        loopsTotal: Int? = nil,
        loopsBacklog: Int? = nil,
        topicsCount: Int? = nil,
        topicsCovered: Int? = nil,
        topicsWorkflowOnly: Int? = nil,
        topicsGap: Int? = nil
    ) {
        self.status = status
        let available = ["observed", "stale", "partial"].contains(status)
        func nonNeg(_ v: Int?) -> Int? { available ? v.flatMap({ $0 >= 0 ? $0 : nil }) : nil }
        self.totalNodes = nonNeg(totalNodes)
        self.greenNodes = nonNeg(greenNodes)
        self.yellowNodes = nonNeg(yellowNodes)
        self.orangeNodes = nonNeg(orangeNodes)
        self.redNodes = nonNeg(redNodes)
        self.closedLoopNodes = nonNeg(closedLoopNodes)
        self.partialNodes = nonNeg(partialNodes)
        self.unmappedStubNodes = nonNeg(unmappedStubNodes)
        self.brokenEdgesTotal = nonNeg(brokenEdgesTotal)
        self.brokenEdgesOpen = nonNeg(brokenEdgesOpen)
        self.brokenEdges = available ? brokenEdges : []
        self.subWorkflowsTotal = nonNeg(subWorkflowsTotal)
        self.loopsTotal = nonNeg(loopsTotal)
        self.loopsBacklog = nonNeg(loopsBacklog)
        self.topicsCount = topicsCount.flatMap { $0 >= 0 ? $0 : nil }
        self.topicsCovered = topicsCovered.flatMap { $0 >= 0 ? $0 : nil }
        self.topicsWorkflowOnly = topicsWorkflowOnly.flatMap { $0 >= 0 ? $0 : nil }
        self.topicsGap = topicsGap.flatMap { $0 >= 0 ? $0 : nil }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let resolvedStatus = (try? container.decodeIfPresent(String.self, forKey: .status)) ?? "unavailable"
        let lamp = try? container.decodeIfPresent(LampCounts.self, forKey: .byLamp)
        let readiness = try? container.decodeIfPresent(ReadinessCounts.self, forKey: .byReadiness)
        let topicCov = try? container.decodeIfPresent(TopicCoverageCounts.self, forKey: .topicsByCoverage)
        self.init(
            status: resolvedStatus,
            totalNodes: try? container.decodeIfPresent(Int.self, forKey: .totalNodes),
            greenNodes: lamp?.green,
            yellowNodes: lamp?.yellow,
            orangeNodes: lamp?.orange,
            redNodes: lamp?.red,
            closedLoopNodes: readiness?.closedLoop,
            partialNodes: readiness?.partial,
            unmappedStubNodes: readiness?.unmappedStub,
            brokenEdgesTotal: try? container.decodeIfPresent(Int.self, forKey: .brokenEdgesTotal),
            brokenEdgesOpen: try? container.decodeIfPresent(Int.self, forKey: .brokenEdgesOpen),
            brokenEdges: (try? container.decodeIfPresent([CapabilityBrokenEdge].self, forKey: .brokenEdges)) ?? [],
            subWorkflowsTotal: try? container.decodeIfPresent(Int.self, forKey: .subWorkflowsTotal),
            loopsTotal: try? container.decodeIfPresent(Int.self, forKey: .loopsTotal),
            loopsBacklog: try? container.decodeIfPresent(Int.self, forKey: .loopsBacklog),
            topicsCount: try? container.decodeIfPresent(Int.self, forKey: .topicsCount),
            topicsCovered: topicCov?.covered,
            topicsWorkflowOnly: topicCov?.workflowOnly,
            topicsGap: topicCov?.gap
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(totalNodes, forKey: .totalNodes)
        try container.encode(
            LampCounts(green: greenNodes, yellow: yellowNodes, orange: orangeNodes, red: redNodes),
            forKey: .byLamp
        )
        try container.encode(
            ReadinessCounts(closedLoop: closedLoopNodes, partial: partialNodes, unmappedStub: unmappedStubNodes),
            forKey: .byReadiness
        )
        try container.encodeIfPresent(brokenEdgesTotal, forKey: .brokenEdgesTotal)
        try container.encodeIfPresent(brokenEdgesOpen, forKey: .brokenEdgesOpen)
        try container.encode(brokenEdges, forKey: .brokenEdges)
        try container.encodeIfPresent(subWorkflowsTotal, forKey: .subWorkflowsTotal)
        try container.encodeIfPresent(loopsTotal, forKey: .loopsTotal)
        try container.encodeIfPresent(loopsBacklog, forKey: .loopsBacklog)
        try container.encodeIfPresent(topicsCount, forKey: .topicsCount)
        try container.encode(
            TopicCoverageCounts(covered: topicsCovered, workflowOnly: topicsWorkflowOnly, gap: topicsGap),
            forKey: .topicsByCoverage
        )
    }
}

public struct CapabilityBareChatHotspot: Codable, Sendable, Equatable, Identifiable {
    public let bucketID: String?
    public let bucketKind: String?
    public let mappedTopicID: String?
    public let sessionCount: Int?
    public let turnCount: Int?
    public let totalTokens: UInt64?
    public let boundSkillsCount: Int?
    public let hitsWeakNode: Bool?
    public let orthogonalCandidateSignal: Bool?

    public var id: String { bucketID ?? mappedTopicID ?? UUID().uuidString }

    enum CodingKeys: String, CodingKey {
        case bucketID = "bucket_id"
        case bucketKind = "bucket_kind"
        case mappedTopicID = "mapped_topic_id"
        case sessionCount = "session_count"
        case turnCount = "turn_count"
        case totalTokens = "total_tokens"
        case boundSkillsCount = "bound_skills_count"
        case hitsWeakNode = "hits_weak_node"
        case orthogonalCandidateSignal = "orthogonal_candidate_signal"
    }

    public init(
        bucketID: String? = nil,
        bucketKind: String? = nil,
        mappedTopicID: String? = nil,
        sessionCount: Int? = nil,
        turnCount: Int? = nil,
        totalTokens: UInt64? = nil,
        boundSkillsCount: Int? = nil,
        hitsWeakNode: Bool? = nil,
        orthogonalCandidateSignal: Bool? = nil
    ) {
        self.bucketID = CapabilityRadarTextScrubber.scrubPaths(bucketID)
        self.bucketKind = CapabilityRadarTextScrubber.scrubPaths(bucketKind)
        self.mappedTopicID = CapabilityRadarTextScrubber.scrubPaths(mappedTopicID)
        self.sessionCount = sessionCount.flatMap { $0 >= 0 ? $0 : nil }
        self.turnCount = turnCount.flatMap { $0 >= 0 ? $0 : nil }
        self.totalTokens = totalTokens
        self.boundSkillsCount = boundSkillsCount.flatMap { $0 >= 0 ? $0 : nil }
        self.hitsWeakNode = hitsWeakNode
        self.orthogonalCandidateSignal = orthogonalCandidateSignal
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedUInt = try? container.decodeIfPresent(UInt64.self, forKey: .totalTokens)
        let decodedInt = try? container.decodeIfPresent(Int64.self, forKey: .totalTokens)
        let fallbackUInt: UInt64? = if let decodedInt, decodedInt >= 0 { UInt64(decodedInt) } else { nil }
        let rawTok = decodedUInt ?? fallbackUInt
        self.init(
            bucketID: try? container.decodeIfPresent(String.self, forKey: .bucketID),
            bucketKind: try? container.decodeIfPresent(String.self, forKey: .bucketKind),
            mappedTopicID: try? container.decodeIfPresent(String.self, forKey: .mappedTopicID),
            sessionCount: try? container.decodeIfPresent(Int.self, forKey: .sessionCount),
            turnCount: try? container.decodeIfPresent(Int.self, forKey: .turnCount),
            totalTokens: rawTok,
            boundSkillsCount: try? container.decodeIfPresent(Int.self, forKey: .boundSkillsCount),
            hitsWeakNode: try? container.decodeIfPresent(Bool.self, forKey: .hitsWeakNode),
            orthogonalCandidateSignal: try? container.decodeIfPresent(Bool.self, forKey: .orthogonalCandidateSignal)
        )
    }
}

public struct CapabilityBareChatSummary: Codable, Sendable, Equatable {
    public static let defaultIsolationNote = "未支持技能归因的采集源已单独隔离，不计入无技能裸聊统计"

    public let status: String
    public let windowDays: Int
    public let windowStart: String?
    public let windowEnd: String?
    public let measuredSessions: Int?
    public let confirmedBareSessions: Int?
    public let confirmedBareTurns: Int?
    public let confirmedBareTokens: UInt64?
    public let multicaBoilerplateFiltered: Int?
    public let unattributedTurns: Int?
    public let unattributedSessions: Int?
    public let unattributedRequests: Int?
    public let isolationNote: String
    public let hotspots: [CapabilityBareChatHotspot]

    enum CodingKeys: String, CodingKey {
        case status
        case collectionStatus = "collection_status"
        case windowDays = "window_days"
        case windowStart = "window_start"
        case windowEnd = "window_end"
        case measuredSessions = "measured_sessions"
        case confirmedBareSessions = "confirmed_bare_sessions"
        case confirmedBareTurns = "confirmed_bare_turns"
        case confirmedBareTokens = "confirmed_bare_tokens"
        case multicaBoilerplateFiltered = "multica_boilerplate_filtered"
        case unattributedTurns = "unattributed_turns"
        case unattributedSessions = "unattributed_sessions"
        case unattributedRequests = "unattributed_requests"
        case unattributedTelemetry = "unattributed_telemetry"
        case isolationNote = "isolation_note"
        case hotspots
    }

    private struct RawConfirmedBareSessions: Decodable {
        let sessionCount: Int?
        let turnCount: Int?
        let totalTokens: UInt64?
        let measuredSessionsInWindow: Int?
        let multicaBoilerplateFiltered: Int?
        enum CodingKeys: String, CodingKey {
            case sessionCount = "session_count"
            case turnCount = "turn_count"
            case totalTokens = "total_tokens"
            case measuredSessionsInWindow = "measured_sessions_in_window"
            case multicaBoilerplateFiltered = "multica_boilerplate_filtered"
        }
    }

    private struct RawUnattributedTelemetry: Decodable {
        let unattributedTurnCount: Int?
        let unattributedSessionCount: Int?
        let unattributedRequestCount: Int?
        enum CodingKeys: String, CodingKey {
            case unattributedTurnCount = "unattributed_turn_count"
            case unattributedSessionCount = "unattributed_session_count"
            case unattributedRequestCount = "unattributed_request_count"
        }
    }

    public init(
        status: String = "unavailable",
        windowDays: Int = 30,
        windowStart: String? = nil,
        windowEnd: String? = nil,
        measuredSessions: Int? = nil,
        confirmedBareSessions: Int? = nil,
        confirmedBareTurns: Int? = nil,
        confirmedBareTokens: UInt64? = nil,
        multicaBoilerplateFiltered: Int? = nil,
        unattributedTurns: Int? = nil,
        unattributedSessions: Int? = nil,
        unattributedRequests: Int? = nil,
        isolationNote: String = CapabilityBareChatSummary.defaultIsolationNote,
        hotspots: [CapabilityBareChatHotspot] = []
    ) {
        self.status = status
        self.windowDays = max(1, windowDays)
        let available = ["observed", "stale", "partial"].contains(status)
        func nonNeg(_ v: Int?) -> Int? { available ? v.flatMap({ $0 >= 0 ? $0 : nil }) : nil }
        self.windowStart = available ? CapabilityRadarTextScrubber.scrubPaths(windowStart) : nil
        self.windowEnd = available ? CapabilityRadarTextScrubber.scrubPaths(windowEnd) : nil
        self.measuredSessions = nonNeg(measuredSessions)
        self.confirmedBareSessions = nonNeg(confirmedBareSessions)
        self.confirmedBareTurns = nonNeg(confirmedBareTurns)
        self.confirmedBareTokens = available ? confirmedBareTokens : nil
        self.multicaBoilerplateFiltered = nonNeg(multicaBoilerplateFiltered)
        self.unattributedTurns = nonNeg(unattributedTurns)
        self.unattributedSessions = nonNeg(unattributedSessions)
        self.unattributedRequests = nonNeg(unattributedRequests)
        let cleanNote = CapabilityRadarTextScrubber.scrubDisplayText(isolationNote)
        self.isolationNote = cleanNote.isEmpty ? Self.defaultIsolationNote : cleanNote
        self.hotspots = available ? hotspots : []
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let resolvedStatus = (try? container.decodeIfPresent(String.self, forKey: .status))
            ?? (try? container.decodeIfPresent(String.self, forKey: .collectionStatus))
            ?? "unavailable"
        let rawConfirmedObj = try? container.decodeIfPresent(RawConfirmedBareSessions.self, forKey: .confirmedBareSessions)
        let rawConfirmedInt = try? container.decodeIfPresent(Int.self, forKey: .confirmedBareSessions)
        let rawUnattr = try? container.decodeIfPresent(RawUnattributedTelemetry.self, forKey: .unattributedTelemetry)
        let decodedUInt = try? container.decodeIfPresent(UInt64.self, forKey: .confirmedBareTokens)
        let decodedInt = try? container.decodeIfPresent(Int64.self, forKey: .confirmedBareTokens)
        let fallbackUInt: UInt64? = if let decodedInt, decodedInt >= 0 { UInt64(decodedInt) } else { nil }
        let rawTok = decodedUInt ?? fallbackUInt ?? rawConfirmedObj?.totalTokens
        let mSessions = (try? container.decodeIfPresent(Int.self, forKey: .measuredSessions))
            ?? rawConfirmedObj?.measuredSessionsInWindow
        let bTurns = (try? container.decodeIfPresent(Int.self, forKey: .confirmedBareTurns))
            ?? rawConfirmedObj?.turnCount
        let mFiltered = (try? container.decodeIfPresent(Int.self, forKey: .multicaBoilerplateFiltered))
            ?? rawConfirmedObj?.multicaBoilerplateFiltered
        let uTurns = (try? container.decodeIfPresent(Int.self, forKey: .unattributedTurns))
            ?? rawUnattr?.unattributedTurnCount
        let uSessions = (try? container.decodeIfPresent(Int.self, forKey: .unattributedSessions))
            ?? rawUnattr?.unattributedSessionCount
        let uRequests = (try? container.decodeIfPresent(Int.self, forKey: .unattributedRequests))
            ?? rawUnattr?.unattributedRequestCount
        let isoNote = (try? container.decodeIfPresent(String.self, forKey: .isolationNote))
            ?? Self.defaultIsolationNote
        let spots = (try? container.decodeIfPresent([CapabilityBareChatHotspot].self, forKey: .hotspots)) ?? []
        self.init(
            status: resolvedStatus,
            windowDays: (try? container.decodeIfPresent(Int.self, forKey: .windowDays)) ?? 30,
            windowStart: try? container.decodeIfPresent(String.self, forKey: .windowStart),
            windowEnd: try? container.decodeIfPresent(String.self, forKey: .windowEnd),
            measuredSessions: mSessions,
            confirmedBareSessions: rawConfirmedInt ?? rawConfirmedObj?.sessionCount,
            confirmedBareTurns: bTurns,
            confirmedBareTokens: rawTok,
            multicaBoilerplateFiltered: mFiltered,
            unattributedTurns: uTurns,
            unattributedSessions: uSessions,
            unattributedRequests: uRequests,
            isolationNote: isoNote,
            hotspots: spots
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encode(windowDays, forKey: .windowDays)
        try container.encodeIfPresent(windowStart, forKey: .windowStart)
        try container.encodeIfPresent(windowEnd, forKey: .windowEnd)
        try container.encodeIfPresent(measuredSessions, forKey: .measuredSessions)
        try container.encodeIfPresent(confirmedBareSessions, forKey: .confirmedBareSessions)
        try container.encodeIfPresent(confirmedBareTurns, forKey: .confirmedBareTurns)
        try container.encodeIfPresent(confirmedBareTokens, forKey: .confirmedBareTokens)
        try container.encodeIfPresent(multicaBoilerplateFiltered, forKey: .multicaBoilerplateFiltered)
        try container.encodeIfPresent(unattributedTurns, forKey: .unattributedTurns)
        try container.encodeIfPresent(unattributedSessions, forKey: .unattributedSessions)
        try container.encodeIfPresent(unattributedRequests, forKey: .unattributedRequests)
        try container.encode(isolationNote, forKey: .isolationNote)
        try container.encode(hotspots, forKey: .hotspots)
    }
}

public enum CapabilityRadarTextScrubber {
    private static let personalPathPattern = #"/(?:Users|home)/[^/\s"'<>]+"#
    private static let forbiddenCodePattern = #"\b(?:S(?:1[0-2]|[1-9])|M[1-5]|E[1-9][a-z]?|L[0-3]|R[1-4](?:_[A-Za-z0-9_]+)?|H[1-5](?:_[A-Za-z0-9_]+)?|HZN[1-5](?:_[A-Za-z0-9_]+)?)(?!-[A-Za-z0-9])\b"#

    public static func scrubPaths(_ raw: String?) -> String? {
        guard let raw else { return nil }
        guard let regex = try? NSRegularExpression(pattern: personalPathPattern) else { return raw }
        let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
        return regex.stringByReplacingMatches(in: raw, range: range, withTemplate: "~")
    }

    public static func scrubDisplayText(_ raw: String?) -> String {
        guard let pathCleaned = scrubPaths(raw) else { return "" }
        guard let regex = try? NSRegularExpression(pattern: forbiddenCodePattern) else { return pathCleaned }
        let ns = pathCleaned as NSString
        let matches = regex.matches(in: pathCleaned, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return pathCleaned }
        let labels: [String: String] = [
            "S": "技能阶段",
            "M": "编排层级",
            "E": "节点",
            "L": "层级",
            "R": "审查规则",
            "H": "改进规则",
            "HZN": "长程规则",
        ]
        var result = pathCleaned
        for match in matches.reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let token = String(result[range])
            let prefix = String(token.prefix { $0.isLetter && $0.isUppercase })
            let suffix = String(token.dropFirst(prefix.count))
            let replacement = "\(labels[prefix] ?? "阶段") \(suffix)"
            result.replaceSubrange(range, with: replacement)
        }
        return result
    }
}

private struct CapabilityRawCoverageSection: Decodable {
    let status: String?
    let reason: String?
}

private struct CapabilityRawGraphLamp: Decodable {
    let green: Int?
    let yellow: Int?
    let orange: Int?
    let red: Int?
}

private struct CapabilityRawGraphReadiness: Decodable {
    let closedLoop: Int?
    let partial: Int?
    let unmappedStub: Int?
    enum CodingKeys: String, CodingKey {
        case closedLoop = "closed_loop"
        case partial
        case unmappedStub = "unmapped_stub"
    }
}

private struct CapabilityRawGraphSummaryCounts: Decodable {
    let totalNodes: Int?
    let byLamp: CapabilityRawGraphLamp?
    let byInternalReadiness: CapabilityRawGraphReadiness?
    let brokenEdgesTotal: Int?
    let brokenEdgesOpen: Int?
    let subWorkflowsTotal: Int?
    let selfEvolutionLoopsTotal: Int?
    let selfEvolutionLoopsBacklog: Int?
    enum CodingKeys: String, CodingKey {
        case totalNodes = "total_nodes"
        case byLamp = "by_lamp"
        case byInternalReadiness = "by_internal_readiness"
        case brokenEdgesTotal = "broken_edges_total"
        case brokenEdgesOpen = "broken_edges_open"
        case subWorkflowsTotal = "sub_workflows_total"
        case selfEvolutionLoopsTotal = "self_evolution_loops_total"
        case selfEvolutionLoopsBacklog = "self_evolution_loops_backlog"
    }
}

private struct CapabilityRawGraphSection: Decodable {
    let summaryCounts: CapabilityRawGraphSummaryCounts?
    let brokenEdges: [CapabilityBrokenEdge]?
    enum CodingKeys: String, CodingKey {
        case summaryCounts = "summary_counts"
        case brokenEdges = "broken_edges"
    }
}

private struct CapabilityRawTopicCoverageCounts: Decodable {
    let covered: Int?
    let workflowOnly: Int?
    let gap: Int?
    enum CodingKeys: String, CodingKey {
        case covered
        case workflowOnly = "workflow_only"
        case gap
    }
}

private struct CapabilityRawTopicJoinMatrix: Decodable {
    let topicCount: Int?
    let summaryByCoverage: CapabilityRawTopicCoverageCounts?
    enum CodingKeys: String, CodingKey {
        case topicCount = "topic_count"
        case summaryByCoverage = "summary_by_coverage"
    }
}

public struct CapabilityRadarSnapshot: Codable, Sendable, Equatable {
    public static let expectedSchemaVersion = "capability-radar/v1"

    public let schemaVersion: String
    public let status: String
    public let generatedAt: String?
    public let asOf: String?
    public let reason: String?
    public let inventoryLayers: CapabilityInventoryLayers
    public let workflowReadiness: CapabilityWorkflowReadiness
    public let bareChat30d: CapabilityBareChatSummary

    public var isAvailable: Bool {
        status == "observed" || status == "stale"
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case status
        case generatedAt = "generated_at"
        case asOf = "as_of"
        case reason
        case inventoryLayers = "inventory_layers"
        case workflowReadiness = "workflow_readiness"
        case bareChat30d = "bare_chat_30d"
        case coverageAndFreshness = "coverage_and_freshness"
        case inventory
        case nodesAndEdges = "nodes_and_edges"
        case topicJoinMatrix = "topic_join_matrix"
        case bareChatGaps = "bare_chat_gaps"
    }

    public init(
        schemaVersion: String = CapabilityRadarSnapshot.expectedSchemaVersion,
        status: String = "unavailable",
        generatedAt: String? = nil,
        asOf: String? = nil,
        reason: String? = nil,
        inventoryLayers: CapabilityInventoryLayers = CapabilityInventoryLayers(),
        workflowReadiness: CapabilityWorkflowReadiness = CapabilityWorkflowReadiness(),
        bareChat30d: CapabilityBareChatSummary = CapabilityBareChatSummary()
    ) {
        self.schemaVersion = schemaVersion
        self.status = status
        self.generatedAt = CapabilityRadarTextScrubber.scrubPaths(generatedAt)
        self.asOf = CapabilityRadarTextScrubber.scrubPaths(asOf)
        self.reason = CapabilityRadarTextScrubber.scrubPaths(reason)
        self.inventoryLayers = inventoryLayers
        self.workflowReadiness = workflowReadiness
        self.bareChat30d = bareChat30d
    }

    public static func unavailable(reason: String = "source_unavailable") -> Self {
        Self(
            schemaVersion: expectedSchemaVersion,
            status: "unavailable",
            generatedAt: nil,
            asOf: nil,
            reason: reason,
            inventoryLayers: CapabilityInventoryLayers(
                canonicalGlobal: CapabilityCanonicalGlobalLayer(status: "unavailable", count: nil, syncedCount: nil),
                repoLocal: CapabilityRepoLocalLayer(status: "unavailable", count: nil, scannedRepoCount: nil),
                workJob: CapabilityWorkJobLayer(status: "unavailable", count: nil, reason: reason),
                hostManaged: CapabilityHostManagedLayer(status: "unavailable", count: nil),
                linkedCollectedTools: CapabilityLinkedToolsLayer(status: "unavailable", repoCount: nil, noteCount: nil)
            ),
            workflowReadiness: CapabilityWorkflowReadiness(status: "unavailable"),
            bareChat30d: CapabilityBareChatSummary(status: "unavailable")
        )
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedSchema = (try? container.decodeIfPresent(String.self, forKey: .schemaVersion)) ?? ""
        guard decodedSchema == Self.expectedSchemaVersion else {
            self = .unavailable(reason: "invalid_schema")
            return
        }
        if container.contains(.inventoryLayers) || container.contains(.workflowReadiness) || container.contains(.bareChat30d) {
            self = Self.decodeNormalized(from: container, schemaVersion: decodedSchema)
        } else {
            self = Self.decodeRaw(from: container, schemaVersion: decodedSchema)
        }
    }

    private static func decodeNormalized(
        from container: KeyedDecodingContainer<CodingKeys>,
        schemaVersion: String
    ) -> Self {
        let resolvedStatus = (try? container.decodeIfPresent(String.self, forKey: .status)) ?? "unavailable"
        let genAt = try? container.decodeIfPresent(String.self, forKey: .generatedAt)
        let decodedAsOf = (try? container.decodeIfPresent(String.self, forKey: .asOf)) ?? genAt
        let decodedReason = try? container.decodeIfPresent(String.self, forKey: .reason)
        let inv = (try? container.decodeIfPresent(CapabilityInventoryLayers.self, forKey: .inventoryLayers))
            ?? CapabilityInventoryLayers()
        let wf = (try? container.decodeIfPresent(CapabilityWorkflowReadiness.self, forKey: .workflowReadiness))
            ?? CapabilityWorkflowReadiness()
        let bc = (try? container.decodeIfPresent(CapabilityBareChatSummary.self, forKey: .bareChat30d))
            ?? CapabilityBareChatSummary()
        return Self(
            schemaVersion: schemaVersion,
            status: resolvedStatus,
            generatedAt: genAt,
            asOf: decodedAsOf,
            reason: decodedReason,
            inventoryLayers: inv,
            workflowReadiness: wf,
            bareChat30d: bc
        )
    }

    private static func decodeRaw(
        from container: KeyedDecodingContainer<CodingKeys>,
        schemaVersion: String
    ) -> Self {
        guard let genAt = try? container.decode(String.self, forKey: .generatedAt),
              let genDate = WorkStatusDerivationHelper.parseActivityTimestamp(genAt),
              let coverage = try? container.decode([String: CapabilityRawCoverageSection].self, forKey: .coverageAndFreshness),
              let rawInv = try? container.decode(CapabilityInventoryLayers.self, forKey: .inventory),
              let rawGraph = try? container.decode(CapabilityRawGraphSection.self, forKey: .nodesAndEdges),
              let rawTopics = try? container.decode(CapabilityRawTopicJoinMatrix.self, forKey: .topicJoinMatrix),
              let rawBare = try? container.decode(CapabilityBareChatSummary.self, forKey: .bareChatGaps) else {
            return .unavailable(reason: "invalid_schema")
        }
        let topStatus = Date().timeIntervalSince(genDate) > 7.0 * 86_400.0 ? "stale" : "observed"
        func sectionStatus(_ current: String, _ key: String) -> String {
            let base = (current != "unavailable" && !current.isEmpty) ? current : (coverage[key]?.status ?? "unavailable")
            return (base == "observed" && topStatus == "stale") ? "stale" : base
        }
        let invLayers = Self.projectRawInventory(rawInv, coverage: coverage, sectionStatus: sectionStatus)
        let wfReadiness = Self.projectRawWorkflow(rawGraph, topics: rawTopics, sectionStatus: sectionStatus)
        let bareSummary = CapabilityBareChatSummary(
            status: sectionStatus(rawBare.status, "aidata_warehouse"),
            windowDays: rawBare.windowDays,
            windowStart: rawBare.windowStart,
            windowEnd: rawBare.windowEnd,
            measuredSessions: rawBare.measuredSessions,
            confirmedBareSessions: rawBare.confirmedBareSessions,
            confirmedBareTurns: rawBare.confirmedBareTurns,
            confirmedBareTokens: rawBare.confirmedBareTokens,
            multicaBoilerplateFiltered: rawBare.multicaBoilerplateFiltered,
            unattributedTurns: rawBare.unattributedTurns,
            unattributedSessions: rawBare.unattributedSessions,
            unattributedRequests: rawBare.unattributedRequests,
            isolationNote: rawBare.isolationNote,
            hotspots: rawBare.hotspots
        )
        return Self(
            schemaVersion: schemaVersion,
            status: topStatus,
            generatedAt: genAt,
            asOf: genAt,
            reason: topStatus == "stale" ? "source_stale" : nil,
            inventoryLayers: invLayers,
            workflowReadiness: wfReadiness,
            bareChat30d: bareSummary
        )
    }

    private static func projectRawInventory(
        _ rawInv: CapabilityInventoryLayers,
        coverage: [String: CapabilityRawCoverageSection],
        sectionStatus: (String, String) -> String
    ) -> CapabilityInventoryLayers {
        CapabilityInventoryLayers(
            canonicalGlobal: CapabilityCanonicalGlobalLayer(
                status: sectionStatus(rawInv.canonicalGlobal.status, "layer1_canonical_skills"),
                count: rawInv.canonicalGlobal.count,
                syncedCount: rawInv.canonicalGlobal.syncedCount
            ),
            repoLocal: CapabilityRepoLocalLayer(
                status: sectionStatus(rawInv.repoLocal.status, "layer2_repo_local_skills"),
                count: rawInv.repoLocal.count,
                scannedRepoCount: rawInv.repoLocal.scannedRepoCount
            ),
            workJob: CapabilityWorkJobLayer(
                status: sectionStatus(rawInv.workJob.status, "layer3_work_job_skills"),
                count: rawInv.workJob.count,
                reason: rawInv.workJob.reason ?? coverage["layer3_work_job_skills"]?.reason
            ),
            hostManaged: CapabilityHostManagedLayer(
                status: sectionStatus(rawInv.hostManaged.status, "layer4_host_managed_skills"),
                count: rawInv.hostManaged.count
            ),
            linkedCollectedTools: CapabilityLinkedToolsLayer(
                status: sectionStatus(rawInv.linkedCollectedTools.status, "linked_collected_tools"),
                repoCount: rawInv.linkedCollectedTools.repoCount,
                noteCount: rawInv.linkedCollectedTools.noteCount
            )
        )
    }

    private static func projectRawWorkflow(
        _ rawGraph: CapabilityRawGraphSection,
        topics: CapabilityRawTopicJoinMatrix,
        sectionStatus: (String, String) -> String
    ) -> CapabilityWorkflowReadiness {
        let wfStatus = sectionStatus("unavailable", "workflow_nodes_catalog")
        let topicAvail = ["observed", "stale", "partial"].contains(sectionStatus("unavailable", "m2_domain_map"))
        let sc = rawGraph.summaryCounts
        return CapabilityWorkflowReadiness(
            status: wfStatus,
            totalNodes: sc?.totalNodes,
            greenNodes: sc?.byLamp?.green,
            yellowNodes: sc?.byLamp?.yellow,
            orangeNodes: sc?.byLamp?.orange,
            redNodes: sc?.byLamp?.red,
            closedLoopNodes: sc?.byInternalReadiness?.closedLoop,
            partialNodes: sc?.byInternalReadiness?.partial,
            unmappedStubNodes: sc?.byInternalReadiness?.unmappedStub,
            brokenEdgesTotal: sc?.brokenEdgesTotal,
            brokenEdgesOpen: sc?.brokenEdgesOpen,
            brokenEdges: rawGraph.brokenEdges ?? [],
            subWorkflowsTotal: sc?.subWorkflowsTotal,
            loopsTotal: sc?.selfEvolutionLoopsTotal,
            loopsBacklog: sc?.selfEvolutionLoopsBacklog,
            topicsCount: topicAvail ? topics.topicCount : nil,
            topicsCovered: topicAvail ? topics.summaryByCoverage?.covered : nil,
            topicsWorkflowOnly: topicAvail ? topics.summaryByCoverage?.workflowOnly : nil,
            topicsGap: topicAvail ? topics.summaryByCoverage?.gap : nil
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(generatedAt, forKey: .generatedAt)
        try container.encodeIfPresent(asOf, forKey: .asOf)
        try container.encodeIfPresent(reason, forKey: .reason)
        try container.encode(inventoryLayers, forKey: .inventoryLayers)
        try container.encode(workflowReadiness, forKey: .workflowReadiness)
        try container.encode(bareChat30d, forKey: .bareChat30d)
    }
}

public struct WorkStatusWorkbenchSnapshot: Codable, Sendable, Equatable {
    public let contract: String
    public let schemaVersion: Int
    public let generatedAt: String?
    public let windowCST: String
    public let windowStart: String?
    public let windowEnd: String?
    public let sourceAsOf: String?
    public let sampleSize: Int
    public let coverageStatus: String
    public let pulse: WorkStatusPulseSummary
    public let trendSummary: WorkStatusTrendSummary
    public let timeSeries: [WorkStatusTimeSeriesPoint]
    public let skillVersionCohorts: [WorkStatusSkillVersionCohort]
    public let repoDeliveredGroups: [WorkStatusRepoDeliveredGroup]
    public let goals: [WorkStatusGoalRow]
    public let capabilityRadar: CapabilityRadarSnapshot?
    public let errors: [String]

    enum CodingKeys: String, CodingKey {
        case contract
        case schemaVersion = "schema_version"
        case generatedAt = "generated_at"
        case windowCST = "window_cst"
        case windowStart = "window_start"
        case windowEnd = "window_end"
        case sourceAsOf = "source_as_of"
        case sampleSize = "sample_size"
        case coverageStatus = "coverage_status"
        case pulse
        case trendSummary = "trend_summary"
        case timeSeries = "time_series"
        case skillVersionCohorts = "skill_version_cohorts"
        case repoDeliveredGroups = "repo_delivered_groups"
        case goals
        case capabilityRadar = "capability_radar"
        case errors
    }

    public init(
        contract: String = "aidash-work-status/v1",
        schemaVersion: Int = 1,
        generatedAt: String? = nil,
        windowCST: String = "14d",
        windowStart: String? = nil,
        windowEnd: String? = nil,
        sourceAsOf: String? = nil,
        sampleSize: Int = 0,
        coverageStatus: String = "unknown",
        pulse: WorkStatusPulseSummary = WorkStatusPulseSummary(),
        trendSummary: WorkStatusTrendSummary? = nil,
        timeSeries: [WorkStatusTimeSeriesPoint]? = nil,
        skillVersionCohorts: [WorkStatusSkillVersionCohort] = [],
        repoDeliveredGroups: [WorkStatusRepoDeliveredGroup]? = nil,
        goals: [WorkStatusGoalRow] = [],
        capabilityRadar: CapabilityRadarSnapshot? = nil,
        errors: [String] = []
    ) {
        self.contract = contract
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.windowCST = windowCST
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.sourceAsOf = sourceAsOf
        self.sampleSize = max(0, sampleSize)
        self.coverageStatus = coverageStatus
        self.pulse = pulse
        let uniqueGoals = WorkStatusDerivationHelper.deduplicateGoals(goals)
        let derivedTrend = WorkStatusDerivationHelper.deriveTimeSeriesAndSummary(from: uniqueGoals)
        self.timeSeries = timeSeries ?? derivedTrend.0
        self.trendSummary = trendSummary ?? derivedTrend.1
        self.skillVersionCohorts = WorkStatusDerivationHelper.deduplicateCohorts(skillVersionCohorts)
        self.repoDeliveredGroups = WorkStatusDerivationHelper.deduplicateRepoGroups(
            repoDeliveredGroups ?? WorkStatusDerivationHelper.deriveRepoDeliveredGroups(from: uniqueGoals)
        )
        self.goals = uniqueGoals
        self.capabilityRadar = capabilityRadar
        self.errors = errors
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedGoals = WorkStatusDerivationHelper.deduplicateGoals(
            (try? container.decode([WorkStatusGoalRow].self, forKey: .goals)) ?? []
        )
        let decodedPulse = (try? container.decode(WorkStatusPulseSummary.self, forKey: .pulse))
            ?? WorkStatusPulseSummary()
        let derivedTrend = WorkStatusDerivationHelper.deriveTimeSeriesAndSummary(from: decodedGoals)
        self.contract = (try? container.decode(String.self, forKey: .contract)) ?? "aidash-work-status/v1"
        self.schemaVersion = (try? container.decode(Int.self, forKey: .schemaVersion)) ?? 1
        self.generatedAt = try? container.decodeIfPresent(String.self, forKey: .generatedAt)
        self.windowCST = (try? container.decode(String.self, forKey: .windowCST)) ?? "14d"
        self.windowStart = try? container.decodeIfPresent(String.self, forKey: .windowStart)
        self.windowEnd = try? container.decodeIfPresent(String.self, forKey: .windowEnd)
        self.sourceAsOf = try? container.decodeIfPresent(String.self, forKey: .sourceAsOf)
        self.sampleSize = max(
            0,
            (try? container.decode(Int.self, forKey: .sampleSize)) ?? decodedPulse.sessionsCount
        )
        self.coverageStatus = (try? container.decode(String.self, forKey: .coverageStatus)) ?? "unknown"
        self.pulse = decodedPulse
        self.timeSeries = (try? container.decodeIfPresent([WorkStatusTimeSeriesPoint].self, forKey: .timeSeries))
            ?? derivedTrend.0
        self.trendSummary = (try? container.decodeIfPresent(WorkStatusTrendSummary.self, forKey: .trendSummary))
            ?? derivedTrend.1
        self.skillVersionCohorts = WorkStatusDerivationHelper.deduplicateCohorts(
            (try? container.decode([WorkStatusSkillVersionCohort].self, forKey: .skillVersionCohorts)) ?? []
        )
        self.repoDeliveredGroups = WorkStatusDerivationHelper.deduplicateRepoGroups(
            (try? container.decodeIfPresent([WorkStatusRepoDeliveredGroup].self, forKey: .repoDeliveredGroups))
                ?? WorkStatusDerivationHelper.deriveRepoDeliveredGroups(from: decodedGoals)
        )
        self.goals = decodedGoals
        self.capabilityRadar = try? container.decodeIfPresent(CapabilityRadarSnapshot.self, forKey: .capabilityRadar)
        self.errors = (try? container.decode([String].self, forKey: .errors)) ?? []
    }
}

public extension WorkStatusGoalRow {
    var isFirstPassReview: Bool {
        let code = reviewRoundBadge?.uppercased() ?? ""
        return code.count == 2 && code.hasPrefix("R") && code.hasSuffix("1")
    }

    var isSecondRoundReview: Bool {
        let code = reviewRoundBadge?.uppercased() ?? ""
        return code.count == 2 && code.hasPrefix("R") && code.hasSuffix("2")
    }
}

public enum LiveDashboardTelemetryReaderSanitizer {
    public static func sanitizeSummary(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let pairs: [(String, String)] = [
            ("session" + "_id", "会话标识"),
            ("SKILL" + ".md", "技能主文档"),
            ("skill_contract" + ".py", "技能门禁工具"),
            ("skill_retro" + ".py", "技能复盘工具"),
            ("agent_retro" + ".py", "轨迹复盘工具"),
            ("python" + "3", "脚本运行"),
            ("inspec" + "tor", "诊断面板"),
        ]
        for (bad, good) in pairs {
            cleaned = cleaned.replacingOccurrences(of: bad, with: good, options: [.caseInsensitive])
        }
        let codePattern = #"\b(?:S(?:[1-9]|1[0-2])|M[1-5]|E[1-9]|L[0-3]|R[1-4](?:_[A-Za-z0-9_]+)?|H[1-5](?:_[A-Za-z0-9_]+)?|HZN[1-5](?:_[A-Za-z0-9_]+)?)(?!-[A-Za-z0-9])\b"#
        if let regex = try? NSRegularExpression(pattern: codePattern) {
            let range = NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned)
            cleaned = regex.stringByReplacingMatches(in: cleaned, range: range, withTemplate: "阶段")
        }
        return cleaned.isEmpty ? nil : cleaned
    }
}

public struct AgentEfficiencyWorkbenchSnapshot: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let windowCST: String
    public let windowStart: String?
    public let windowEnd: String?
    public let sourceAsOf: String?
    public let sampleSize: Int
    public let coverageStatus: String
    public let roles: [AgentRoleEfficiencyRow]
    public let roundSummary: AgentRoundDistributionSummary
    public let dailySeries: [AgentDailyEfficiencyPoint]
    public let agentRetro: AgentRetroWorkbenchSummary?

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case windowCST = "window_cst"
        case windowStart = "window_start"
        case windowEnd = "window_end"
        case sourceAsOf = "source_as_of"
        case sampleSize = "sample_size"
        case coverageStatus = "coverage_status"
        case roles
        case roleBreakdown = "role_breakdown"
        case roundSummary = "round_summary"
        case roundDistribution = "round_distribution"
        case dailySeries = "daily_series"
        case dailyTrend = "daily_trend"
        case agentRetro = "agent_retro"
    }

    public init(
        schemaVersion: Int = 1,
        windowCST: String = "14d",
        windowStart: String? = nil,
        windowEnd: String? = nil,
        sourceAsOf: String? = nil,
        sampleSize: Int = 0,
        coverageStatus: String = "unknown",
        roles: [AgentRoleEfficiencyRow] = [],
        roundSummary: AgentRoundDistributionSummary = AgentRoundDistributionSummary(),
        dailySeries: [AgentDailyEfficiencyPoint] = [],
        agentRetro: AgentRetroWorkbenchSummary? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.windowCST = windowCST
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.sourceAsOf = sourceAsOf
        self.sampleSize = sampleSize
        self.coverageStatus = coverageStatus
        self.roles = roles
        self.roundSummary = roundSummary
        self.dailySeries = dailySeries
        self.agentRetro = agentRetro
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = (try? container.decode(Int.self, forKey: .schemaVersion)) ?? 1
        self.windowCST = (try? container.decode(String.self, forKey: .windowCST)) ?? "14d"
        self.windowStart = try? container.decodeIfPresent(String.self, forKey: .windowStart)
        self.windowEnd = try? container.decodeIfPresent(String.self, forKey: .windowEnd)
        self.sourceAsOf = try? container.decodeIfPresent(String.self, forKey: .sourceAsOf)
        self.sampleSize = (try? container.decode(Int.self, forKey: .sampleSize)) ?? 0
        self.coverageStatus = (try? container.decode(String.self, forKey: .coverageStatus)) ?? "unknown"
        self.roles = (try? container.decode([AgentRoleEfficiencyRow].self, forKey: .roles))
            ?? (try? container.decode([AgentRoleEfficiencyRow].self, forKey: .roleBreakdown))
            ?? []
        self.roundSummary = (try? container.decode(AgentRoundDistributionSummary.self, forKey: .roundSummary))
            ?? (try? container.decode(AgentRoundDistributionSummary.self, forKey: .roundDistribution))
            ?? AgentRoundDistributionSummary()
        self.dailySeries = (try? container.decode([AgentDailyEfficiencyPoint].self, forKey: .dailySeries))
            ?? (try? container.decode([AgentDailyEfficiencyPoint].self, forKey: .dailyTrend))
            ?? []
        self.agentRetro = try? container.decodeIfPresent(AgentRetroWorkbenchSummary.self, forKey: .agentRetro)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(windowCST, forKey: .windowCST)
        try container.encodeIfPresent(windowStart, forKey: .windowStart)
        try container.encodeIfPresent(windowEnd, forKey: .windowEnd)
        try container.encodeIfPresent(sourceAsOf, forKey: .sourceAsOf)
        try container.encode(sampleSize, forKey: .sampleSize)
        try container.encode(coverageStatus, forKey: .coverageStatus)
        try container.encode(roles, forKey: .roles)
        try container.encode(roundSummary, forKey: .roundSummary)
        try container.encode(dailySeries, forKey: .dailySeries)
        try container.encodeIfPresent(agentRetro, forKey: .agentRetro)
    }
}

public struct RealQuotaSnapshot: Sendable, Equatable {
    public let claudeSevenDayUsedFraction: Double?
    public let claudeFiveHourUsedFraction: Double?
    public let cursorWeeklyUsedFraction: Double?
    public let grokSevenDayUsedFraction: Double?
    public let kimiSevenDayUsedFraction: Double?
    public let kimiFiveHourUsedFraction: Double?
    public let claudeResetText: String?
    public let cursorResetText: String?
    public let grokResetText: String?
    public let kimiResetText: String?
    public let claudeReadAtDate: Date?
    public let grokReadAtDate: Date?

    public init(
        claudeSevenDayUsedFraction: Double? = nil,
        claudeFiveHourUsedFraction: Double? = nil,
        cursorWeeklyUsedFraction: Double? = nil,
        grokSevenDayUsedFraction: Double? = nil,
        kimiSevenDayUsedFraction: Double? = nil,
        kimiFiveHourUsedFraction: Double? = nil,
        claudeResetText: String? = nil,
        cursorResetText: String? = nil,
        grokResetText: String? = nil,
        kimiResetText: String? = nil,
        claudeReadAtDate: Date? = nil,
        grokReadAtDate: Date? = nil
    ) {
        self.claudeSevenDayUsedFraction = claudeSevenDayUsedFraction
        self.claudeFiveHourUsedFraction = claudeFiveHourUsedFraction
        self.cursorWeeklyUsedFraction = cursorWeeklyUsedFraction
        self.grokSevenDayUsedFraction = grokSevenDayUsedFraction
        self.kimiSevenDayUsedFraction = kimiSevenDayUsedFraction
        self.kimiFiveHourUsedFraction = kimiFiveHourUsedFraction
        self.claudeResetText = claudeResetText
        self.cursorResetText = cursorResetText
        self.grokResetText = grokResetText
        self.kimiResetText = kimiResetText
        self.claudeReadAtDate = claudeReadAtDate
        self.grokReadAtDate = grokReadAtDate
    }
}

public actor DashboardBackgroundTelemetryActor {
    public static let shared = DashboardBackgroundTelemetryActor()
    private var cachedKimiKey: String?
    private var cachedKimiStats: LiveDashboardTelemetryReader.KimiTelemetryStats?

    public func computeMenuBarTelemetry(
        forDate dateString: String,
        fallbackUsage: CLITokenUsageSnapshot,
        timeZone: TimeZone = .current
    ) -> (entries: [CLICostQuotaEntry], trends: [TrendDataPoint])? {
        guard LiveDashboardTelemetryReader.isLiveEnvironment else { return nil }
        let home = LiveMenuBarSystemStatusProvider.realUserHomeDirectoryURL()
        return LiveDashboardTelemetryReader.computeMenuBarDatasetOffMain(
            forDate: dateString,
            homeURL: home,
            fallbackUsage: fallbackUsage,
            cachedKimiKey: &cachedKimiKey,
            cachedKimiStats: &cachedKimiStats,
            timeZone: timeZone
        )
    }
}

@MainActor
public final class DashboardTelemetryMainActorCache {
    public static var cachedTopicCatalogKey: String?
    public static var cachedTopicCatalog: [DashboardTopic]?
    public static var cachedKimiKey: String?
    public static var cachedKimiStats: LiveDashboardTelemetryReader.KimiTelemetryStats?
    public static var cachedMagpieRankingKey: String?
    public static var cachedMagpieRankingRows: [AgentRankingRow]?
    public static var cachedLiveEfficiencyKey: String?
    public static var cachedLiveEfficiencySummary: LiveDashboardTelemetryReader.LiveEfficiencySummary?
}

@MainActor
// swiftlint:disable:next type_body_length
public enum LiveDashboardTelemetryReader {
    public typealias TopicMapDataReader = (URL) -> Data?
    public typealias HerdrCommandRunner = ([String]) -> String?

    private struct TopicMapEnvelope: Decodable {
        struct Group: Decodable {
            let group: String
            let topics: [Topic]
        }
        struct Topic: Decodable {
            let topicID: String
            let title: String
            let group: String?
            let targetRepo: String
            let cwd: String
            let keywords: [String]
            let aliases: [String]

            // swiftlint:disable:next nesting
            enum CodingKeys: String, CodingKey {
                case topicID = "topic_id"
                case title, group
                case targetRepo = "target_repo"
                case cwd, keywords, aliases
            }
        }
        let groups: [Group]
    }

    public struct HerdrWorkspaceRecord: Codable, Sendable, Equatable {
        public let workspaceID: String
        public let label: String
        public let activeTabID: String?
        public let paneCount: Int

        public init(workspaceID: String, label: String, activeTabID: String? = nil, paneCount: Int = 1) {
            self.workspaceID = workspaceID
            self.label = label
            self.activeTabID = activeTabID
            self.paneCount = paneCount
        }
    }

    public struct HerdrAgentRecord: Codable, Sendable, Equatable {
        public let workspaceID: String
        public let paneID: String
        public let cwd: String?
        public let foregroundCwd: String?
        public let terminalTitle: String?
        public let name: String?

        public init(workspaceID: String, paneID: String, cwd: String? = nil, foregroundCwd: String? = nil, terminalTitle: String? = nil, name: String? = nil) {
            self.workspaceID = workspaceID
            self.paneID = paneID
            self.cwd = cwd
            self.foregroundCwd = foregroundCwd
            self.terminalTitle = terminalTitle
            self.name = name
        }
    }

    public struct HerdrM2SessionSnapshot: Codable, Sendable, Equatable {
        public let workspaces: [HerdrWorkspaceRecord]
        public let agents: [HerdrAgentRecord]

        public init(workspaces: [HerdrWorkspaceRecord] = [], agents: [HerdrAgentRecord] = []) {
            self.workspaces = workspaces
            self.agents = agents
        }

        @MainActor
        public func bindings(for topics: [DashboardTopic]) -> [String: DashboardM2SessionBinding] {
            var result: [String: DashboardM2SessionBinding] = [:]
            for topic in topics {
                let binding = LiveDashboardTelemetryReader.bind(topic: topic, workspaces: workspaces, agents: agents)
                result[topic.id] = binding
            }
            return result
        }
    }

    nonisolated public static var isLiveEnvironment: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
            && ProcessInfo.processInfo.environment["XCTestBundlePath"] == nil
    }

    @MainActor
    public static func loadTopicCatalog(
        homeURL: URL? = nil,
        dataReader: TopicMapDataReader? = nil
    ) -> [DashboardTopic] {
        let home = homeURL ?? LiveMenuBarSystemStatusProvider.realUserHomeDirectoryURL()
        let candidates = [
            home.appendingPathComponent(".agents/skills/personal-m2-assistant/references/m2-domain-map.json"),
            home.appendingPathComponent("Development/user-skills/skills/personal-m2-assistant/references/m2-domain-map.json"),
            home.appendingPathComponent(".copilot/skills/personal-m2-assistant/references/m2-domain-map.json")
        ]
        if dataReader == nil {
            let cacheKey = candidates.map(fileCacheSignature(for:)).joined(separator: "|")
            if DashboardTelemetryMainActorCache.cachedTopicCatalogKey == cacheKey,
               let cached = DashboardTelemetryMainActorCache.cachedTopicCatalog {
                return cached
            }
            let read: TopicMapDataReader = { try? Data(contentsOf: $0) }
            let decoder = JSONDecoder()
            for url in candidates {
                guard let data = read(url), let envelope = try? decoder.decode(TopicMapEnvelope.self, from: data) else { continue }
                let topics = envelope.groups.flatMap { group in
                    group.topics.map { raw in
                        DashboardTopic(
                            id: raw.topicID, title: raw.title, group: raw.group ?? group.group,
                            targetRepo: raw.targetRepo, cwd: raw.cwd, keywords: raw.keywords, aliases: raw.aliases
                        )
                    }
                }
                if !topics.isEmpty {
                    DashboardTelemetryMainActorCache.cachedTopicCatalogKey = cacheKey
                    DashboardTelemetryMainActorCache.cachedTopicCatalog = topics
                    return topics
                }
            }
            DashboardTelemetryMainActorCache.cachedTopicCatalogKey = cacheKey
            DashboardTelemetryMainActorCache.cachedTopicCatalog = DashboardTopicCatalog.builtInTopics
            return DashboardTopicCatalog.builtInTopics
        }
        let read = dataReader ?? { try? Data(contentsOf: $0) }
        let decoder = JSONDecoder()
        for url in candidates {
            guard let data = read(url), let envelope = try? decoder.decode(TopicMapEnvelope.self, from: data) else { continue }
            let topics = envelope.groups.flatMap { group in
                group.topics.map { raw in
                    DashboardTopic(
                        id: raw.topicID, title: raw.title, group: raw.group ?? group.group,
                        targetRepo: raw.targetRepo, cwd: raw.cwd, keywords: raw.keywords, aliases: raw.aliases
                    )
                }
            }
            if !topics.isEmpty { return topics }
        }
        return DashboardTopicCatalog.builtInTopics
    }

    public static func productionHerdrCommandRunner(_ arguments: [String]) -> String? {
        guard FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/herdr") else { return nil }
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/herdr")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            return String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
        } catch {
            return nil
        }
    }

    public static func loadHerdrM2SessionSnapshot(
        commandRunner: HerdrCommandRunner? = nil
    ) -> HerdrM2SessionSnapshot {
        guard isLiveEnvironment || commandRunner != nil else { return HerdrM2SessionSnapshot() }
        let run = commandRunner ?? productionHerdrCommandRunner
        guard let workspaceOutput = run(["workspace", "list"]),
              let agentOutput = run(["agent", "list"]) else { return HerdrM2SessionSnapshot() }
        return parseHerdrM2SessionSnapshot(workspaceOutput: workspaceOutput, agentOutput: agentOutput)
    }

    public static func parseHerdrM2SessionSnapshot(workspaceOutput: String, agentOutput: String) -> HerdrM2SessionSnapshot {
        func object(from output: String) -> [String: Any]? {
            guard let data = output.data(using: .utf8) else { return nil }
            return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }
        let workspaceRoot = object(from: workspaceOutput)?["result"] as? [String: Any]
        let workspaceRows = (workspaceRoot?["workspaces"] as? [[String: Any]] ?? []).compactMap { row -> HerdrWorkspaceRecord? in
            guard let id = (row["workspace_id"] as? String) ?? (row["id"] as? String), !id.isEmpty,
                  let label = row["label"] as? String else { return nil }
            return HerdrWorkspaceRecord(workspaceID: id, label: label, activeTabID: row["active_tab_id"] as? String, paneCount: row["pane_count"] as? Int ?? 1)
        }
        let agentRoot = object(from: agentOutput)?["result"] as? [String: Any]
        let agentRows = (agentRoot?["agents"] as? [[String: Any]] ?? []).compactMap { row -> HerdrAgentRecord? in
            guard let workspaceID = row["workspace_id"] as? String,
                  let paneID = row["pane_id"] as? String else { return nil }
            return HerdrAgentRecord(
                workspaceID: workspaceID, paneID: paneID, cwd: row["cwd"] as? String,
                foregroundCwd: row["foreground_cwd"] as? String,
                terminalTitle: (row["terminal_title_stripped"] as? String) ?? (row["terminal_title"] as? String),
                name: row["name"] as? String
            )
        }
        return HerdrM2SessionSnapshot(workspaces: workspaceRows, agents: agentRows)
    }

    nonisolated private static func bind(topic: DashboardTopic, workspaces: [HerdrWorkspaceRecord], agents: [HerdrAgentRecord]) -> DashboardM2SessionBinding {
        let knownWorkspaceIDs: [String: [String]] = [
            "sapphire-china-bugs": ["w1"], "sapphire-smartbanner": ["w10"], "sapphire-notification": ["w25"],
            "flightbook-status": ["w27"], "aidash-aidata": ["w55"], "info-teams": ["w5N"], "info-email": ["w5M"],
            "skills-workflow": ["w5A", "w5K"]
        ]
        let knownIDs = knownWorkspaceIDs[topic.id] ?? []
        let knownWorkspace = workspaces.first { knownIDs.contains($0.workspaceID) }
        let candidates = workspaces.filter { workspace in
            let text = [workspace.label, workspace.workspaceID].joined(separator: " ").lowercased()
            let agentText = agents.filter { $0.workspaceID == workspace.workspaceID }
                .flatMap { [$0.cwd ?? "", $0.foregroundCwd ?? "", $0.terminalTitle ?? "", $0.name ?? ""] }
                .joined(separator: " ").lowercased()
            return text.contains(topic.id.lowercased()) || agentText.contains(topic.id.lowercased())
                || topic.keywords.contains { text.localizedCaseInsensitiveContains($0) || agentText.localizedCaseInsensitiveContains($0) }
                || topic.aliases.contains { text.localizedCaseInsensitiveContains($0) || agentText.localizedCaseInsensitiveContains($0) }
                || text.localizedCaseInsensitiveContains(topic.title)
        }
        guard let workspace = knownWorkspace ?? candidates.sorted(by: { $0.workspaceID < $1.workspaceID }).first else {
            return DashboardM2SessionBinding(topicID: topic.id, targetRepo: topic.targetRepo)
        }
        let agent = agents.first { $0.workspaceID == workspace.workspaceID && $0.paneID.hasSuffix(":p1") }
            ?? agents.first { $0.workspaceID == workspace.workspaceID }
        return DashboardM2SessionBinding(
            topicID: topic.id, paneID: agent?.paneID ?? "\(workspace.workspaceID):p1",
            workspaceID: workspace.workspaceID, workspaceLabel: workspace.label, targetRepo: topic.targetRepo
        )
    }

    public static func loadLiveDataset(
        forDate dateString: String,
        fallbackUsage: CLITokenUsageSnapshot,
        timeZone: TimeZone = .current
    ) -> (entries: [CLICostQuotaEntry], rankings: [AgentRankingRow], trends: [TrendDataPoint])? {
        guard isLiveEnvironment else { return nil }
        let home = LiveMenuBarSystemStatusProvider.realUserHomeDirectoryURL()
        return loadDataset(forDate: dateString, homeURL: home, fallbackUsage: fallbackUsage, timeZone: timeZone)
    }

    nonisolated internal static func computeMenuBarDatasetOffMain(
        forDate dateString: String,
        homeURL: URL,
        fallbackUsage: CLITokenUsageSnapshot,
        cachedKimiKey: inout String?,
        cachedKimiStats: inout KimiTelemetryStats?,
        includeSystemBinaries: Bool = isLiveEnvironment,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> (entries: [CLICostQuotaEntry], trends: [TrendDataPoint])? {
        let ravenURL = homeURL.appendingPathComponent("Library/Application Support/raven/raven.db")
        let copilotURL = homeURL.appendingPathComponent(".copilot/session-store.db")
        let warehouseURL = homeURL.appendingPathComponent("Development/AIDash/aidata/L3_merge/warehouse.db")
        let quotasURL = homeURL.appendingPathComponent(".config/magpie/quotas.json")
        let claudeQuotaURL = homeURL.appendingPathComponent(".config/claude/gtt-weekly-remaining-pct.json")
        let kimiUsagesURL = homeURL.appendingPathComponent(".kimi-code/usages.json")

        let hasAnyDatabase = FileManager.default.fileExists(atPath: ravenURL.path)
            || FileManager.default.fileExists(atPath: copilotURL.path)
            || FileManager.default.fileExists(atPath: warehouseURL.path)
            || FileManager.default.fileExists(atPath: quotasURL.path)
            || FileManager.default.fileExists(atPath: homeURL.appendingPathComponent(".kimi-code").path)
            || FileManager.default.fileExists(atPath: homeURL.appendingPathComponent(".grok").path)
        guard hasAnyDatabase else { return nil }

        let quotas = readQuotas(
            magpieQuotasURL: quotasURL,
            claudeFallbackURL: claudeQuotaURL,
            kimiUsagesURL: kimiUsagesURL,
            fallbackUsage: fallbackUsage,
            now: now
        )
        let codexStats = queryRavenCLIStats(dbURL: ravenURL, clientPrefix: "codex", dateString: dateString, timeZone: timeZone)
        let copilotSessionStats = queryCopilotSessionStats(dbURL: copilotURL, dateString: dateString, timeZone: timeZone)
        let copilotRavenStats = queryRavenCLIStats(dbURL: ravenURL, clientPrefix: "magpie", dateString: dateString, timeZone: timeZone)
        let claudeRavenStats = queryRavenCLIStats(dbURL: ravenURL, clientPrefix: "claude", dateString: dateString, timeZone: timeZone)
        let claudeWarehouseStats = queryWarehouseClaudeStats(dbURL: warehouseURL, dateString: dateString, timeZone: timeZone)
        let deviceTokenStats = queryDeviceTokenStats(dbURL: warehouseURL, dateString: dateString)
        let kimiStats = computeKimiStats(
            homeURL: homeURL,
            dateString: dateString,
            timeZone: timeZone,
            cachedKey: &cachedKimiKey,
            cachedStats: &cachedKimiStats
        )
        let grokStats = queryGrokStats(homeURL: homeURL, ravenURL: ravenURL, dateString: dateString, timeZone: timeZone)
        let deepseekStats = queryRavenCLIStats(dbURL: ravenURL, clientPrefix: "deepseek", dateString: dateString, timeZone: timeZone)

        let entries = buildCLIEntries(
            homeURL: homeURL,
            includeSystemBinaries: includeSystemBinaries,
            now: now,
            quotas: quotas,
            codexStats: codexStats,
            copilotSessionStats: copilotSessionStats,
            copilotRavenStats: copilotRavenStats,
            claudeRavenStats: claudeRavenStats,
            claudeWarehouseStats: claudeWarehouseStats,
            kimiStats: kimiStats,
            deviceTokenStats: deviceTokenStats,
            grokStats: grokStats,
            deepseekStats: deepseekStats
        )
        let trends = querySevenDayTrends(
            ravenURL: ravenURL, copilotURL: copilotURL, warehouseURL: warehouseURL, dateString: dateString,
            kimiDailyBuckets: kimiStats.dailyBuckets, grokDailyBuckets: grokStats.dailyBuckets,
            fallbackEntries: entries, timeZone: timeZone
        )
        return (entries, trends)
    }

    public typealias ScheduledPulseLaunchctl = @MainActor ([String]) -> LaunchdAgentInstaller.LaunchctlResult
    public typealias ScheduledJobFileReader = @MainActor (URL) -> Data?

    public static let productionScheduledPulseLaunchctl: ScheduledPulseLaunchctl = { args in
        LaunchdAgentInstaller.runLaunchctl(args)
    }

    @MainActor
    public static func loadScheduledPulseSnapshot(
        now: Date = Date(),
        statuses: [ScheduledJobStatus]? = nil,
        launchctl: ScheduledPulseLaunchctl? = nil,
        registry: [ScheduledJobDefinition]? = nil,
        fileReader: ScheduledJobFileReader? = nil,
        homeURL: URL? = nil
    ) -> ScheduledPulseSnapshot {
        if let statuses {
            return ScheduledPulseSnapshot(capturedAt: now, jobs: statuses)
        }
        guard isLiveEnvironment || launchctl != nil || fileReader != nil || homeURL != nil else {
            return ScheduledPulseSnapshot.defaultSnapshot(now: now)
        }
        let useExternalSchedulerFallback = launchctl == nil
        let effect: ScheduledPulseLaunchctl
        if let launchctl {
            effect = launchctl
        } else if isLiveEnvironment {
            effect = productionScheduledPulseLaunchctl
        } else {
            effect = { args in
                .init(arguments: args, terminationStatus: 3, stdout: "", stderr: "", launchError: nil)
            }
        }
        let resolvedHome = homeURL ?? LiveMenuBarSystemStatusProvider.realUserHomeDirectoryURL()
        let read = fileReader ?? productionScheduledJobFileReader
        let decoder = scheduledJobStateDecoder()
        let domain = "gui/\(getuid())"
        let jobs = (registry ?? ScheduledPulseRegistry.jobs).map { definition in
            guard definition.isLive else {
                return ScheduledJobStatus(definition: definition, health: .reserved)
            }
            let result = effect(["print", "\(domain)/\(definition.launchAgentLabel)"])
            let state = useExternalSchedulerFallback
                ? readState(
                    from: resolvedHome
                        .appendingPathComponent("Library/Application Support/AIDash/jobs", isDirectory: true)
                        .appendingPathComponent(definition.id.rawValue, isDirectory: true)
                        .appendingPathComponent("state.json"),
                    iCloudURL: iCloudSyncRootURL(homeURL: resolvedHome)
                        .appendingPathComponent("jobs", isDirectory: true)
                        .appendingPathComponent(definition.id.rawValue, isDirectory: true)
                        .appendingPathComponent("state.json"),
                    definition: definition,
                    decoder: decoder,
                    read: read
                )
                : nil
            return scheduledJobStatus(
                definition: definition,
                result: result,
                state: state,
                useExternalSchedulerFallback: useExternalSchedulerFallback
            )
        }
        return ScheduledPulseSnapshot(capturedAt: now, jobs: jobs)
    }

    private static func scheduledJobStatus(
        definition: ScheduledJobDefinition,
        result: LaunchdAgentInstaller.LaunchctlResult,
        state: ScheduledJobState? = nil,
        useExternalSchedulerFallback: Bool = false
    ) -> ScheduledJobStatus {
        let lastRun = parseLaunchdDate(from: result.stdout, keys: ["last run", "last exit time"])
        let lastTick = parseLaunchdDate(from: result.stdout, keys: ["last tick"]) ?? lastRun
        let exitCode = parseLaunchdExitCode(from: result.stdout)
        let runningPID = parseLaunchdInteger(from: result.stdout, key: "pid")
        guard result.succeeded else {
            let isAbsent = result.launchError == nil && (result.terminationStatus == 3 || result.terminationStatus == 113)
            if isAbsent && useExternalSchedulerFallback {
                return ScheduledJobStatus(
                    definition: definition,
                    health: state?.isProblem == true ? .critical : .healthy,
                    isLoaded: false,
                    lastRun: state?.lastRunAt,
                    lastTick: state?.lastRunAt
                )
            }
            return ScheduledJobStatus(
                definition: definition,
                health: isAbsent ? .expectedOnButIdle : .critical,
                isLoaded: false,
                runningPID: runningPID,
                lastExitCode: exitCode,
                lastRun: lastRun,
                lastTick: lastTick,
                lastError: isAbsent ? nil : result.diagnosticSummary
            )
        }
        let health: ScheduledPulseHealth = exitCode.map { $0 == 0 ? .healthy : .critical } ?? .healthy
        return ScheduledJobStatus(
            definition: definition,
            health: health,
            isLoaded: true,
            runningPID: runningPID,
            lastExitCode: exitCode,
            lastRun: lastRun,
            lastTick: lastTick,
            lastError: health == .healthy ? nil : "last exit code \(exitCode ?? -1)"
        )
    }

    private static func parseLaunchdExitCode(from output: String) -> Int32? {
        parseLaunchdInteger(from: output, key: "last exit code")
    }

    private static func parseLaunchdInteger(from output: String, key: String) -> Int32? {
        for line in output.split(separator: "\n") {
            guard line.lowercased().contains(key) else { continue }
            let number = line.split(whereSeparator: { !$0.isNumber && $0 != "-" }).last
            if let number, let value = Int32(String(number)) { return value }
        }
        return nil
    }

    private static func parseLaunchdDate(from output: String, keys: [String]) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        for line in output.split(separator: "\n") {
            let lower = line.lowercased()
            guard keys.contains(where: { lower.contains($0) }),
                  let value = line.split(separator: "=", maxSplits: 1).last else { continue }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if let date = fractional.date(from: trimmed) ?? standard.date(from: trimmed) {
                return date
            }
        }
        return nil
    }

    public static func isCloudDocsPath(_ url: URL) -> Bool {
        let path = url.path
        return path.contains("/Mobile Documents/com~apple~CloudDocs")
            || path.contains("/com~apple~CloudDocs")
    }

    public static let productionScheduledJobFileReader: ScheduledJobFileReader = { url in
        guard !isCloudDocsPath(url) else { return nil }
        return try? Data(contentsOf: url)
    }

    public static func iCloudSyncRootURL(homeURL: URL) -> URL {
        if let mirrorOverride = ProcessInfo.processInfo.environment["AIDASH_ICLOUD_MIRROR_DIR"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !mirrorOverride.isEmpty {
            return URL(fileURLWithPath: mirrorOverride, isDirectory: true)
        }
        return homeURL.appendingPathComponent(".aidash/icloud-mirror", isDirectory: true)
    }

    @MainActor
    public static func selectFresherArtifactData(
        localURL: URL,
        iCloudURL: URL,
        fileReader: ScheduledJobFileReader? = nil
    ) -> (data: Data, url: URL)? {
        let read = fileReader ?? productionScheduledJobFileReader
        let local = read(localURL)
        let cloud = read(iCloudURL)
        switch (local, cloud) {
        case (nil, nil): return nil
        case (let data?, nil): return (data, localURL)
        case (nil, let data?): return (data, iCloudURL)
        case (let localData?, let cloudData?):
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let standardFormatter = ISO8601DateFormatter()
            standardFormatter.formatOptions = [.withInternetDateTime]
            func timestamp(_ data: Data) -> Date? {
                guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
                for key in ["generated_at", "updatedAt", "lastRunAt", "source_as_of"] {
                    guard let value = object[key] as? String else { continue }
                    if let date = formatter.date(from: value) ?? standardFormatter.date(from: value) { return date }
                }
                return nil
            }
            if let localDate = timestamp(localData), let cloudDate = timestamp(cloudData), localDate != cloudDate {
                return cloudDate > localDate ? (cloudData, iCloudURL) : (localData, localURL)
            }
            let localMTime = isCloudDocsPath(localURL)
                ? nil
                : (try? localURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            let cloudMTime = isCloudDocsPath(iCloudURL)
                ? nil
                : (try? iCloudURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            if let localMTime, let cloudMTime, localMTime != cloudMTime {
                return cloudMTime > localMTime ? (cloudData, iCloudURL) : (localData, localURL)
            }
            return (localData, localURL)
        }
    }

    @MainActor
    public static func loadScheduledJobFrameworkSnapshot(
        now: Date = Date(),
        fileReader: ScheduledJobFileReader? = nil,
        homeURL: URL? = nil,
        acknowledgedActionIDs: Set<String> = [],
        launchctl: ScheduledPulseLaunchctl? = nil,
        registry: [ScheduledJobDefinition]? = nil
    ) -> ScheduledJobFrameworkSnapshot {
        guard isLiveEnvironment || fileReader != nil || homeURL != nil || launchctl != nil else {
            return ScheduledJobFrameworkSnapshot(capturedAt: now, entries: [])
        }
        let resolvedHome = homeURL ?? LiveMenuBarSystemStatusProvider.realUserHomeDirectoryURL()
        let read = fileReader ?? productionScheduledJobFileReader
        let launchdStatuses: [ScheduledPulseJobID: ScheduledJobStatus]
        if isLiveEnvironment || launchctl != nil || fileReader != nil || homeURL != nil {
            let pulseSnapshot = loadScheduledPulseSnapshot(
                now: now,
                launchctl: launchctl,
                registry: registry,
                fileReader: fileReader,
                homeURL: homeURL
            )
            launchdStatuses = Dictionary(uniqueKeysWithValues: pulseSnapshot.jobs.map { ($0.id, $0) })
        } else {
            launchdStatuses = [:]
        }
        let decoder = scheduledJobStateDecoder()
        let root = resolvedHome.appendingPathComponent("Library/Application Support/AIDash/jobs", isDirectory: true)
        let iCloudRoot = iCloudSyncRootURL(homeURL: resolvedHome).appendingPathComponent("jobs", isDirectory: true)
        let entries = (registry ?? ScheduledPulseRegistry.jobs).map { definition in
            let directory = root.appendingPathComponent(definition.id.rawValue, isDirectory: true)
            let iCloudDirectory = iCloudRoot.appendingPathComponent(definition.id.rawValue, isDirectory: true)
            let state = readState(
                from: directory.appendingPathComponent("state.json"),
                iCloudURL: iCloudDirectory.appendingPathComponent("state.json"),
                definition: definition,
                decoder: decoder,
                read: read
            )
            let actions = readActions(
                from: directory.appendingPathComponent("actions.jsonl"),
                iCloudURL: iCloudDirectory.appendingPathComponent("actions.jsonl"),
                definition: definition,
                decoder: decoder,
                read: read
            ).filter { !$0.isAcknowledged(in: acknowledgedActionIDs) }
            return ScheduledJobFrameworkEntry(
                definition: definition,
                state: state,
                actions: actions,
                launchdStatus: launchdStatuses[definition.id]
            )
        }
        return ScheduledJobFrameworkSnapshot(capturedAt: now, entries: entries)
    }

    private static func scheduledJobStateDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: string) {
                return date
            }
            let standard = ISO8601DateFormatter()
            standard.formatOptions = [.withInternetDateTime]
            if let date = standard.date(from: string) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO8601 date string: \(string)"
            )
        }
        return decoder
    }

    @MainActor
    private static func readState(
        from url: URL,
        iCloudURL: URL,
        definition: ScheduledJobDefinition,
        decoder: JSONDecoder,
        read: @escaping ScheduledJobFileReader
    ) -> ScheduledJobState? {
        guard let data = selectFresherArtifactData(localURL: url, iCloudURL: iCloudURL, fileReader: read)?.data,
              let state = try? decoder.decode(ScheduledJobState.self, from: data),
              state.id == definition.id else { return nil }
        return state
    }

    @MainActor
    private static func readActions(
        from url: URL,
        iCloudURL: URL,
        definition: ScheduledJobDefinition,
        decoder: JSONDecoder,
        read: @escaping ScheduledJobFileReader
    ) -> [ScheduledJobAction] {
        guard let data = selectFresherArtifactData(localURL: url, iCloudURL: iCloudURL, fileReader: read)?.data,
              let text = String(data: data, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: { $0.isNewline }).compactMap { line in
            let lineData = Data(line.utf8)
            if let wireAction = try? decoder.decode(JobActionsAction.self, from: lineData),
               wireAction.jobID == definition.id.rawValue {
                if definition.id == .aidataDigest, !isPersonalJobAction(wireAction) { return nil }
                let controls = wireAction.controls.compactMap { control -> ScheduledJobActionControl? in
                    guard let kind = ScheduledJobActionControlKind(rawValue: control.kind.rawValue) else { return nil }
                    return ScheduledJobActionControl(
                        id: control.id,
                        kind: kind,
                        title: control.title,
                        options: control.options,
                        maxLength: control.maxLength
                    )
                }
                guard !controls.isEmpty else { return nil }
                return ScheduledJobAction(
                    id: wireAction.id,
                    jobID: definition.id,
                    createdAt: wireAction.createdAt,
                    title: wireAction.title,
                    descriptionMd: wireAction.descriptionMd,
                    controls: controls,
                    revision: wireAction.revision
                )
            }
            // Digest actions must pass the typed personal contract. Its legacy parser
            // must not reopen an excluded/malformed work record after decoding fails.
            if definition.id == .aidataDigest { return nil }
            if let object = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  let rawControls = object["controls"] as? [[String: Any]],
                  !rawControls.isEmpty,
                  let id = object["id"] as? String,
                  let jobRaw = object["jobID"] as? String,
                  let jobID = ScheduledPulseJobID(rawValue: jobRaw),
                  jobID == definition.id,
                  let title = object["title"] as? String,
                  let description = object["descriptionMd"] as? String {
                let controls = rawControls.compactMap { item -> ScheduledJobActionControl? in
                    guard let controlID = item["id"] as? String,
                          let kindRaw = item["kind"] as? String,
                          let kind = ScheduledJobActionControlKind(rawValue: kindRaw),
                          let controlTitle = item["title"] as? String else { return nil }
                    return ScheduledJobActionControl(id: controlID, kind: kind, title: controlTitle, options: item["options"] as? [String] ?? [], maxLength: item["maxLength"] as? Int)
                }
                return ScheduledJobAction(id: id, jobID: jobID, title: title, descriptionMd: description, controls: controls)
            }
            if let action = try? decoder.decode(ScheduledJobAction.self, from: lineData), action.jobID == definition.id {
                return action
            }
            guard let object = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  let id = object["id"] as? String,
                  let jobRaw = object["jobID"] as? String,
                  let jobID = ScheduledPulseJobID(rawValue: jobRaw),
                  jobID == definition.id,
                  let title = object["title"] as? String,
                  let description = object["descriptionMd"] as? String else { return nil }
            let controls = (object["controls"] as? [[String: Any]] ?? []).compactMap { item -> ScheduledJobActionControl? in
                guard let controlID = item["id"] as? String,
                      let kindRaw = item["kind"] as? String,
                      let kind = ScheduledJobActionControlKind(rawValue: kindRaw),
                      let title = item["title"] as? String else { return nil }
                return ScheduledJobActionControl(
                    id: controlID,
                    kind: kind,
                    title: title,
                    options: item["options"] as? [String] ?? [],
                    maxLength: item["maxLength"] as? Int
                )
            }
            return ScheduledJobAction(id: id, jobID: jobID, title: title, descriptionMd: description, controls: controls)
        }
    }

    @MainActor
    public static func loadDataset(
        forDate dateString: String,
        homeURL: URL,
        fallbackUsage: CLITokenUsageSnapshot,
        includeSystemBinaries: Bool = isLiveEnvironment,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> (entries: [CLICostQuotaEntry], rankings: [AgentRankingRow], trends: [TrendDataPoint])? {
        let ravenURL = homeURL.appendingPathComponent("Library/Application Support/raven/raven.db")
        let copilotURL = homeURL.appendingPathComponent(".copilot/session-store.db")
        let warehouseURL = homeURL.appendingPathComponent("Development/AIDash/aidata/L3_merge/warehouse.db")
        let quotasURL = homeURL.appendingPathComponent(".config/magpie/quotas.json")
        let claudeQuotaURL = homeURL.appendingPathComponent(".config/claude/gtt-weekly-remaining-pct.json")
        let kimiUsagesURL = homeURL.appendingPathComponent(".kimi-code/usages.json")

        let quotas = readQuotas(
            magpieQuotasURL: quotasURL,
            claudeFallbackURL: claudeQuotaURL,
            kimiUsagesURL: kimiUsagesURL,
            fallbackUsage: fallbackUsage,
            now: now
        )

        let codexStats = queryRavenCLIStats(dbURL: ravenURL, clientPrefix: "codex", dateString: dateString, timeZone: timeZone)
        let copilotSessionStats = queryCopilotSessionStats(dbURL: copilotURL, dateString: dateString, timeZone: timeZone)
        let copilotRavenStats = queryRavenCLIStats(dbURL: ravenURL, clientPrefix: "magpie", dateString: dateString, timeZone: timeZone)
        let claudeRavenStats = queryRavenCLIStats(dbURL: ravenURL, clientPrefix: "claude", dateString: dateString, timeZone: timeZone)
        let claudeWarehouseStats = queryWarehouseClaudeStats(dbURL: warehouseURL, dateString: dateString, timeZone: timeZone)
        let deviceTokenStats = queryDeviceTokenStats(dbURL: warehouseURL, dateString: dateString)
        let kimiStats = queryKimiStats(homeURL: homeURL, dateString: dateString, timeZone: timeZone)
        let grokStats = queryGrokStats(homeURL: homeURL, ravenURL: ravenURL, dateString: dateString, timeZone: timeZone)
        let deepseekStats = queryRavenCLIStats(dbURL: ravenURL, clientPrefix: "deepseek", dateString: dateString, timeZone: timeZone)

        let hasAnyDatabase = FileManager.default.fileExists(atPath: ravenURL.path)
            || FileManager.default.fileExists(atPath: copilotURL.path)
            || FileManager.default.fileExists(atPath: warehouseURL.path)
            || FileManager.default.fileExists(atPath: quotasURL.path)
            || FileManager.default.fileExists(atPath: homeURL.appendingPathComponent(".kimi-code").path)
            || FileManager.default.fileExists(atPath: homeURL.appendingPathComponent(".grok").path)
        guard hasAnyDatabase else { return nil }

        let entries = buildCLIEntries(
            homeURL: homeURL,
            includeSystemBinaries: includeSystemBinaries,
            now: now,
            quotas: quotas,
            codexStats: codexStats,
            copilotSessionStats: copilotSessionStats,
            copilotRavenStats: copilotRavenStats,
            claudeRavenStats: claudeRavenStats,
            claudeWarehouseStats: claudeWarehouseStats,
            kimiStats: kimiStats,
            deviceTokenStats: deviceTokenStats,
            grokStats: grokStats,
            deepseekStats: deepseekStats
        )
        let rankings = queryRealRankings(ravenURL: ravenURL, copilotURL: copilotURL, dateString: dateString, fallbackEntries: entries, timeZone: timeZone)
        let trends = querySevenDayTrends(
            ravenURL: ravenURL, copilotURL: copilotURL, warehouseURL: warehouseURL, dateString: dateString,
            kimiDailyBuckets: kimiStats.dailyBuckets, grokDailyBuckets: grokStats.dailyBuckets,
            fallbackEntries: entries, timeZone: timeZone
        )
        return (entries, rankings, trends)
    }

    nonisolated public static func isCLIInstalled(
        _ cli: AgentCLIKind,
        homeURL: URL,
        includeSystemBinaries: Bool = isLiveEnvironment
    ) -> Bool {
        let fm = FileManager.default
        let binaryName: String
        var candidatePaths: [URL] = []
        switch cli {
        case .claude:
            binaryName = "claude"
            candidatePaths = [
                homeURL.appendingPathComponent(".local/bin/claude"),
                homeURL.appendingPathComponent(".claude"),
                homeURL.appendingPathComponent(".config/claude/gtt-weekly-remaining-pct.json")
            ]
        case .codex:
            binaryName = "codex"
            candidatePaths = [
                homeURL.appendingPathComponent(".local/bin/codex"),
                homeURL.appendingPathComponent(".codex/config.toml"),
                homeURL.appendingPathComponent(".codex/sessions")
            ]
        case .copilot:
            binaryName = "copilot"
            candidatePaths = [
                homeURL.appendingPathComponent(".local/bin/copilot"),
                homeURL.appendingPathComponent(".copilot/config.json"),
                homeURL.appendingPathComponent(".copilot/session-store.db")
            ]
        case .kimi:
            binaryName = "kimi"
            candidatePaths = [
                homeURL.appendingPathComponent(".kimi-code/bin/kimi"),
                homeURL.appendingPathComponent(".local/bin/kimi"),
                homeURL.appendingPathComponent(".kimi-code/session_index.jsonl"),
                homeURL.appendingPathComponent(".kimi-code/credentials/kimi-code.json"),
                homeURL.appendingPathComponent(".kimi/credentials/kimi-code.json")
            ]
        case .grok:
            binaryName = "grok"
            candidatePaths = [
                homeURL.appendingPathComponent(".grok/bin/grok"),
                homeURL.appendingPathComponent(".local/bin/grok"),
                homeURL.appendingPathComponent(".grok/auth.json"),
                homeURL.appendingPathComponent(".grok/config.toml"),
                homeURL.appendingPathComponent(".grok/sessions")
            ]
        case .deepseek:
            binaryName = "deepseek"
            candidatePaths = [
                homeURL.appendingPathComponent(".local/bin/deepseek"),
                homeURL.appendingPathComponent(".deepseek/config.json"),
                homeURL.appendingPathComponent(".deepseek/config.toml"),
                homeURL.appendingPathComponent(".deepseek/auth.json"),
                homeURL.appendingPathComponent(".deepseek/sessions")
            ]
        }
        if includeSystemBinaries {
            candidatePaths.append(URL(fileURLWithPath: "/opt/homebrew/bin/\(binaryName)"))
            candidatePaths.append(URL(fileURLWithPath: "/usr/local/bin/\(binaryName)"))
        }
        return candidatePaths.contains { fm.fileExists(atPath: $0.path) }
    }

    nonisolated public static func detectClaudeAuthState(
        homeURL: URL,
        quotas: RealQuotaSnapshot,
        now: Date = Date()
    ) -> CLIAuthState {
        let loginsURL = homeURL.appendingPathComponent(".config/magpie/logins.json")
        guard let data = try? Data(contentsOf: loginsURL),
              let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            if let readAt = quotas.claudeReadAtDate, now.timeIntervalSince(readAt) <= 86_400 {
                return .authenticated
            }
            return .notLoggedIn(loginCommand: "claude login")
        }
        guard let claudeLogin = items.first(where: { ($0["agent"] as? String) == "claude" }) else {
            return .notLoggedIn(loginCommand: "claude login")
        }
        if let auth = claudeLogin["auth"] as? [String: Any],
           let oauth = auth["claudeAiOauth"] as? [String: Any],
           let expiresMs = (oauth["expiresAt"] as? NSNumber)?.doubleValue,
           expiresMs / 1000.0 < now.timeIntervalSince1970 {
            let reason = DashboardL10n.format("dashboard.auth.expired_hint_format", "Auth expired · run %@", "claude login")
            return .authExpired(reason: reason, loginCommand: "claude login")
        }
        if let readAt = quotas.claudeReadAtDate {
            if now.timeIntervalSince(readAt) > 86_400 {
                let reason = DashboardL10n.format("dashboard.auth.expired_hint_format", "Auth expired · run %@", "claude login")
                return .authExpired(reason: reason, loginCommand: "claude login")
            }
            return .authenticated
        }
        if quotas.claudeSevenDayUsedFraction != nil {
            return .authenticated
        }
        return .notLoggedIn(loginCommand: "claude login")
    }

    nonisolated public static func detectKimiAuthState(
        homeURL: URL,
        kimiStats: KimiTelemetryStats,
        now: Date = Date()
    ) -> CLIAuthState {
        if kimiStats.isQuotaExhausted {
            return .quotaExhausted(
                reason: DashboardL10n.tr("dashboard.auth.kimi_quota_exhausted", "Weekly quota exhausted (429)")
            )
        }
        let credCandidates = [
            homeURL.appendingPathComponent(".kimi-code/credentials/kimi-code.json"),
            homeURL.appendingPathComponent(".kimi/credentials/kimi-code.json")
        ]
        guard let credURL = credCandidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }),
              let data = try? Data(contentsOf: credURL),
              !data.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .notLoggedIn(loginCommand: "kimi login")
        }
        let token = (obj["access_token"] as? String) ?? ""
        if token.isEmpty {
            return .notLoggedIn(loginCommand: "kimi login")
        }
        if let expiresAt = (obj["expires_at"] as? NSNumber)?.doubleValue {
            let expSec = expiresAt > 10_000_000_000 ? expiresAt / 1000.0 : expiresAt
            if expSec < now.timeIntervalSince1970 && kimiStats.latestCompletedTimestamp <= expSec {
                let reason = DashboardL10n.format("dashboard.auth.login_expired_hint_format", "Login expired · run %@", "kimi login")
                return .authExpired(reason: reason, loginCommand: "kimi login")
            }
        }
        return .authenticated
    }

    nonisolated public static func detectGrokAuthState(
        homeURL: URL,
        quotas: RealQuotaSnapshot,
        now: Date = Date()
    ) -> CLIAuthState {
        let authURL = homeURL.appendingPathComponent(".grok/auth.json")
        let pluginAuthURL = homeURL.appendingPathComponent(".config/magpie/plugin-auth.json")
        var grokExpiresDate: Date?
        var hasGrokAuthEntry = false

        if let data = try? Data(contentsOf: authURL),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for (_, val) in root {
                guard let entry = val as? [String: Any] else { continue }
                hasGrokAuthEntry = true
                if let expStr = entry["expires_at"] as? String, let parsed = parseISO8601Date(expStr) {
                    grokExpiresDate = parsed
                } else if let expNum = (entry["expires_at"] as? NSNumber)?.doubleValue {
                    let sec = expNum > 10_000_000_000 ? expNum / 1000.0 : expNum
                    grokExpiresDate = Date(timeIntervalSince1970: sec)
                }
            }
        }

        var pluginValid = false
        if let pData = try? Data(contentsOf: pluginAuthURL),
           let pRoot = try? JSONSerialization.jsonObject(with: pData) as? [String: Any],
           let grokPlugin = pRoot["grok"] as? [String: Any],
           let expMs = (grokPlugin["expires"] as? NSNumber)?.doubleValue {
            hasGrokAuthEntry = true
            let sec = expMs > 10_000_000_000 ? expMs / 1000.0 : expMs
            if sec >= now.timeIntervalSince1970 {
                pluginValid = true
            }
        }

        if !hasGrokAuthEntry && quotas.grokSevenDayUsedFraction == nil {
            return .notLoggedIn(loginCommand: "grok login")
        }
        if let expDate = grokExpiresDate, expDate < now, !pluginValid {
            let reason = DashboardL10n.format("dashboard.auth.expired_hint_format", "Auth expired · run %@", "grok login")
            return .authExpired(reason: reason, loginCommand: "grok login")
        }
        return .authenticated
    }

    // swiftlint:disable:next function_parameter_count
    nonisolated private static func buildCLIEntries(
        homeURL: URL,
        includeSystemBinaries: Bool,
        now: Date,
        quotas: RealQuotaSnapshot,
        codexStats: CLIWindowStats,
        copilotSessionStats: CLIWindowStats,
        copilotRavenStats: CLIWindowStats,
        claudeRavenStats: CLIWindowStats,
        claudeWarehouseStats: CLIWindowStats,
        kimiStats: KimiTelemetryStats,
        deviceTokenStats: DeviceTokenStats,
        grokStats: GrokTelemetryStats,
        deepseekStats: CLIWindowStats
    ) -> [CLICostQuotaEntry] {
        let weeklyQuotaLabel = DashboardL10n.tr("dashboard.quota.weekly_label", "7d Quota")
        let claudeQuotaLabel = DashboardL10n.tr("dashboard.quota.claude_7d_label", "Pro 7d Quota")
        let mergedCodex = mergeIntradayWithDeviceStats(local: codexStats, deviceTokenStats: deviceTokenStats, cli: .codex)
        let mergedCopilot = mergeCopilotStats(session: copilotSessionStats, raven: copilotRavenStats, deviceTokenStats: deviceTokenStats)
        let mergedClaude = mergeClaudeStats(raven: claudeRavenStats, warehouse: claudeWarehouseStats, deviceTokenStats: deviceTokenStats)
        let emptyStats = CLIWindowStats()
        var entries: [CLICostQuotaEntry] = []
        if isCLIInstalled(.claude, homeURL: homeURL, includeSystemBinaries: includeSystemBinaries) {
            entries.append(makeClaudeEntry(homeURL: homeURL, now: now, quotas: quotas, claudeRavenStats: mergedClaude, claudeWarehouseStats: emptyStats, claudeQuotaLabel: claudeQuotaLabel, deviceContributions: deviceTokenStats.contributions[.claude] ?? []))
        }
        if isCLIInstalled(.codex, homeURL: homeURL, includeSystemBinaries: includeSystemBinaries) {
            entries.append(makeCodexEntry(homeURL: homeURL, quotas: quotas, codexStats: mergedCodex, weeklyQuotaLabel: weeklyQuotaLabel, deviceContributions: deviceTokenStats.contributions[.codex] ?? []))
        }
        if isCLIInstalled(.kimi, homeURL: homeURL, includeSystemBinaries: includeSystemBinaries) {
            entries.append(makeKimiEntry(homeURL: homeURL, now: now, quotas: quotas, kimiStats: kimiStats, weeklyQuotaLabel: weeklyQuotaLabel, deviceContributions: deviceTokenStats.contributions[.kimi] ?? []))
        }
        if isCLIInstalled(.copilot, homeURL: homeURL, includeSystemBinaries: includeSystemBinaries) {
            entries.append(makeCopilotEntry(homeURL: homeURL, copilotSessionStats: mergedCopilot, copilotRavenStats: emptyStats, deviceContributions: deviceTokenStats.contributions[.copilot] ?? []))
        }
        if isCLIInstalled(.grok, homeURL: homeURL, includeSystemBinaries: includeSystemBinaries) {
            entries.append(makeGrokEntry(homeURL: homeURL, now: now, quotas: quotas, grokStats: grokStats, weeklyQuotaLabel: weeklyQuotaLabel))
        }
        if isCLIInstalled(.deepseek, homeURL: homeURL, includeSystemBinaries: includeSystemBinaries) {
            entries.append(makeDeepSeekEntry(homeURL: homeURL, deepseekStats: deepseekStats))
        }
        return entries
    }

    nonisolated private static func mergeCopilotStats(
        session: CLIWindowStats, raven: CLIWindowStats, deviceTokenStats: DeviceTokenStats
    ) -> CLIWindowStats {
        let local = session.dayRuns == 0 && raven.dayRuns > 0
            ? raven
            : CLIWindowStats(
                dayRuns: session.dayRuns, dayIn: session.dayIn, dayOut: session.dayOut, dayCache: session.dayCache,
                weekIn: max(session.weekIn, raven.weekIn), weekOut: max(session.weekOut, raven.weekOut), weekCache: max(session.weekCache, raven.weekCache),
                modelsSummary: session.modelsSummary.isEmpty ? raven.modelsSummary : session.modelsSummary
            )
        return mergeIntradayWithDeviceStats(local: local, deviceTokenStats: deviceTokenStats, cli: .copilot)
    }

    nonisolated private static func mergeClaudeStats(
        raven: CLIWindowStats, warehouse: CLIWindowStats, deviceTokenStats: DeviceTokenStats
    ) -> CLIWindowStats {
        let local = CLIWindowStats(
            dayRuns: raven.dayRuns + warehouse.dayRuns, dayIn: raven.dayIn + warehouse.dayIn,
            dayOut: raven.dayOut + warehouse.dayOut, dayCache: raven.dayCache + warehouse.dayCache,
            weekIn: raven.weekIn + warehouse.weekIn, weekOut: raven.weekOut + warehouse.weekOut,
            weekCache: raven.weekCache + warehouse.weekCache, modelsSummary: raven.modelsSummary
        )
        return mergeIntradayWithDeviceStats(local: local, deviceTokenStats: deviceTokenStats, cli: .claude)
    }

    nonisolated private static func makeKimiEntry(
        homeURL: URL, now: Date, quotas: RealQuotaSnapshot, kimiStats: KimiTelemetryStats,
        weeklyQuotaLabel: String, deviceContributions: [DeviceTokenContribution]
    ) -> CLICostQuotaEntry {
        let kimiAuth = detectKimiAuthState(homeURL: homeURL, kimiStats: kimiStats, now: now)
        let isExhausted = (kimiAuth.badgeTitle == DashboardL10n.tr("dashboard.auth.badge_quota_exhausted", "Quota Exhausted"))
        let isAuthenticated = (kimiAuth == .authenticated)
        let kimi7dQuota: Double? = isExhausted ? 1.0 : (isAuthenticated ? (quotas.kimiSevenDayUsedFraction ?? 0.0) : nil)
        let kimi5hQuota: Double? = isAuthenticated ? quotas.kimiFiveHourUsedFraction : nil
        return CLICostQuotaEntry(
            id: "cli-kimi", cliFilter: .kimi, displayName: "Kimi CLI", modelTag: "Kimi Code (5h / 7d)",
            todayCostUSD: 0.0, periodCostUSD: 0.0, quotaLimitUSD: 100.0,
            activeTokens: kimiStats.dayTokens, cacheTokens: 0, interactionCount: kimiStats.dayRuns,
            isAvailable: true, quotaUsedOverride: kimi7dQuota,
            quotaLabel: (isAuthenticated || isExhausted) ? weeklyQuotaLabel : nil,
            periodTotalTokens: kimiStats.weekTokens, secondaryQuotaUsed: kimi5hQuota,
            secondaryQuotaLabel: kimi5hQuota != nil ? "5h" : nil,
            quotaResetText: isAuthenticated ? quotas.kimiResetText : nil,
            authState: kimiAuth, deviceContributions: deviceContributions
        )
    }

    nonisolated private static func makeGrokEntry(
        homeURL: URL, now: Date, quotas: RealQuotaSnapshot, grokStats: GrokTelemetryStats, weeklyQuotaLabel: String
    ) -> CLICostQuotaEntry {
        let grokAuth = detectGrokAuthState(homeURL: homeURL, quotas: quotas, now: now)
        let grokQuota = grokAuth == .authenticated ? quotas.grokSevenDayUsedFraction : nil
        return CLICostQuotaEntry(
            id: "cli-grok", cliFilter: .grok, displayName: "Grok CLI",
            modelTag: grokStats.modelsSummary.isEmpty ? "grok-4.7-build" : grokStats.modelsSummary,
            todayCostUSD: grokStats.dayCostUSD, periodCostUSD: grokStats.weekCostUSD, quotaLimitUSD: 100.0,
            activeTokens: grokStats.dayActiveTokens, cacheTokens: grokStats.dayCacheTokens, interactionCount: grokStats.dayRuns,
            isAvailable: true, quotaUsedOverride: grokQuota,
            quotaLabel: grokQuota != nil ? weeklyQuotaLabel : nil,
            periodTotalTokens: grokStats.weekTotalTokens,
            quotaResetText: grokAuth == .authenticated ? quotas.grokResetText : nil,
            authState: grokAuth
        )
    }

    nonisolated private static func makeDeepSeekEntry(homeURL: URL, deepseekStats: CLIWindowStats) -> CLICostQuotaEntry {
        let hasDeepSeekConfig = FileManager.default.fileExists(atPath: homeURL.appendingPathComponent(".deepseek/config.json").path)
            || FileManager.default.fileExists(atPath: homeURL.appendingPathComponent(".deepseek/config.toml").path)
            || FileManager.default.fileExists(atPath: homeURL.appendingPathComponent(".deepseek/auth.json").path)
            || (deepseekStats.weekIn + deepseekStats.weekOut) > 0
        let deepseekAuth: CLIAuthState = hasDeepSeekConfig ? .authenticated : .notLoggedIn(loginCommand: "deepseek login")
        return CLICostQuotaEntry(
            id: "cli-deepseek", cliFilter: .deepseek, displayName: "DeepSeek CLI",
            modelTag: deepseekStats.modelsSummary.isEmpty ? "deepseek-chat / reasoner" : deepseekStats.modelsSummary,
            todayCostUSD: 0.0, periodCostUSD: 0.0, quotaLimitUSD: 100.0,
            activeTokens: deepseekStats.dayIn + deepseekStats.dayOut, cacheTokens: deepseekStats.dayCache,
            interactionCount: deepseekStats.dayRuns, isAvailable: true, quotaUsedOverride: nil, quotaLabel: nil,
            periodTotalTokens: deepseekStats.weekIn + deepseekStats.weekOut + deepseekStats.weekCache,
            authState: deepseekAuth
        )
    }

    nonisolated private static func makeClaudeEntry(
        homeURL: URL, now: Date, quotas: RealQuotaSnapshot,
        claudeRavenStats: CLIWindowStats, claudeWarehouseStats: CLIWindowStats, claudeQuotaLabel: String,
        deviceContributions: [DeviceTokenContribution] = []
    ) -> CLICostQuotaEntry {
        let dayIn = claudeRavenStats.dayIn + claudeWarehouseStats.dayIn
        let dayOut = claudeRavenStats.dayOut + claudeWarehouseStats.dayOut
        let dayCache = claudeRavenStats.dayCache + claudeWarehouseStats.dayCache
        let dayRuns = claudeRavenStats.dayRuns + claudeWarehouseStats.dayRuns
        let weekIn = claudeRavenStats.weekIn + claudeWarehouseStats.weekIn
        let weekOut = claudeRavenStats.weekOut + claudeWarehouseStats.weekOut
        let weekCache = claudeRavenStats.weekCache + claudeWarehouseStats.weekCache
        let todayCost = computeCostUSD(input: dayIn, output: dayOut, cache: dayCache, inRate: 3.0, outRate: 15.0, cacheRate: 0.30)
        let weekCost = computeCostUSD(input: weekIn, output: weekOut, cache: weekCache, inRate: 3.0, outRate: 15.0, cacheRate: 0.30)
        let auth = detectClaudeAuthState(homeURL: homeURL, quotas: quotas, now: now)
        let validQuota = auth == .authenticated ? quotas.claudeSevenDayUsedFraction : nil
        return CLICostQuotaEntry(
            id: "cli-claude", cliFilter: .claude, displayName: "Claude Code", modelTag: "Claude Pro (5h / 7d)",
            todayCostUSD: todayCost, periodCostUSD: weekCost, quotaLimitUSD: 100.0,
            activeTokens: dayIn + dayOut, cacheTokens: dayCache, interactionCount: dayRuns,
            isAvailable: true, quotaUsedOverride: validQuota,
            quotaLabel: auth == .authenticated && validQuota != nil ? claudeQuotaLabel : nil,
            periodTotalTokens: weekIn + weekOut + weekCache,
            secondaryQuotaUsed: auth == .authenticated ? quotas.claudeFiveHourUsedFraction : nil,
            secondaryQuotaLabel: auth == .authenticated ? "5h" : nil,
            quotaResetText: auth == .authenticated ? quotas.claudeResetText : nil,
            authState: auth,
            deviceContributions: deviceContributions
        )
    }

    nonisolated private static func makeCodexEntry(
        homeURL: URL, quotas: RealQuotaSnapshot, codexStats: CLIWindowStats, weeklyQuotaLabel: String,
        deviceContributions: [DeviceTokenContribution] = []
    ) -> CLICostQuotaEntry {
        let todayCost = computeCostUSD(input: codexStats.dayIn, output: codexStats.dayOut, cache: codexStats.dayCache, inRate: 1.25, outRate: 10.0, cacheRate: 0.125)
        let weekCost = computeCostUSD(input: codexStats.weekIn, output: codexStats.weekOut, cache: codexStats.weekCache, inRate: 1.25, outRate: 10.0, cacheRate: 0.125)
        let hasConfig = FileManager.default.fileExists(atPath: homeURL.appendingPathComponent(".codex/config.toml").path)
            || codexStats.weekIn + codexStats.weekOut > 0
            || quotas.cursorWeeklyUsedFraction != nil
        let auth: CLIAuthState = hasConfig ? .authenticated : .notLoggedIn(loginCommand: "codex login")
        return CLICostQuotaEntry(
            id: "cli-codex", cliFilter: .codex, displayName: "Codex CLI",
            modelTag: codexStats.modelsSummary.isEmpty ? "gpt-6.1-sol / gemini-4-argon" : codexStats.modelsSummary,
            todayCostUSD: todayCost, periodCostUSD: weekCost, quotaLimitUSD: 100.0,
            activeTokens: codexStats.dayIn + codexStats.dayOut, cacheTokens: codexStats.dayCache, interactionCount: codexStats.dayRuns,
            isAvailable: true, quotaUsedOverride: quotas.cursorWeeklyUsedFraction ?? 0.0,
            quotaLabel: auth == .authenticated ? weeklyQuotaLabel : nil,
            periodTotalTokens: codexStats.weekIn + codexStats.weekOut + codexStats.weekCache,
            quotaResetText: quotas.cursorResetText, authState: auth,
            deviceContributions: deviceContributions
        )
    }

    nonisolated private static func makeCopilotEntry(
        homeURL: URL, copilotSessionStats: CLIWindowStats, copilotRavenStats: CLIWindowStats,
        deviceContributions: [DeviceTokenContribution] = []
    ) -> CLICostQuotaEntry {
        let useRaven = copilotSessionStats.dayRuns == 0 && copilotRavenStats.dayRuns > 0
        let dayIn = useRaven ? copilotRavenStats.dayIn : copilotSessionStats.dayIn
        let dayOut = useRaven ? copilotRavenStats.dayOut : copilotSessionStats.dayOut
        let dayCache = useRaven ? copilotRavenStats.dayCache : copilotSessionStats.dayCache
        let dayRuns = useRaven ? copilotRavenStats.dayRuns : copilotSessionStats.dayRuns
        let weekIn = max(copilotSessionStats.weekIn, copilotRavenStats.weekIn)
        let weekOut = max(copilotSessionStats.weekOut, copilotRavenStats.weekOut)
        let weekCache = max(copilotSessionStats.weekCache, copilotRavenStats.weekCache)
        let todayCost = computeCostUSD(input: dayIn, output: dayOut, cache: dayCache, inRate: 1.25, outRate: 10.0, cacheRate: 0.125)
        let weekCost = computeCostUSD(input: weekIn, output: weekOut, cache: weekCache, inRate: 1.25, outRate: 10.0, cacheRate: 0.125)
        let hasConfig = FileManager.default.fileExists(atPath: homeURL.appendingPathComponent(".copilot/config.json").path)
            || FileManager.default.fileExists(atPath: homeURL.appendingPathComponent(".copilot/session-store.db").path)
            || (weekIn + weekOut) > 0
        let auth: CLIAuthState = hasConfig ? .authenticated : .notLoggedIn(loginCommand: "copilot login")
        return CLICostQuotaEntry(
            id: "cli-copilot", cliFilter: .copilot, displayName: "Copilot CLI",
            modelTag: copilotSessionStats.modelsSummary.isEmpty ? "gemini-4-argon / gpt-5.6-luna" : copilotSessionStats.modelsSummary,
            todayCostUSD: todayCost, periodCostUSD: weekCost, quotaLimitUSD: 100.0,
            activeTokens: dayIn + dayOut, cacheTokens: dayCache, interactionCount: dayRuns,
            isAvailable: true, quotaUsedOverride: 0.0, quotaLabel: nil,
            periodTotalTokens: weekIn + weekOut + weekCache, authState: auth,
            deviceContributions: deviceContributions
        )
    }

    nonisolated private static func computeCostUSD(input: UInt64, output: UInt64, cache: UInt64, inRate: Double, outRate: Double, cacheRate: Double) -> Double {
        (Double(input) / 1_000_000.0) * inRate + (Double(output) / 1_000_000.0) * outRate + (Double(cache) / 1_000_000.0) * cacheRate
    }

    nonisolated internal static func mergeIntradayWithDeviceStats(
        local: CLIWindowStats,
        deviceTokenStats: DeviceTokenStats,
        cli: DashboardCLIFilter
    ) -> CLIWindowStats {
        guard let warehouseAll = deviceTokenStats.byCLI[cli] else { return local }
        let localWarehouse = deviceTokenStats.localByCLI[cli] ?? CLIWindowStats()
        let remote = deviceTokenStats.remoteByCLI[cli] ?? CLIWindowStats()
        let freshLocalDayRuns = max(local.dayRuns, localWarehouse.dayRuns)
        let freshLocalDayIn = max(local.dayIn, localWarehouse.dayIn)
        let freshLocalDayOut = max(local.dayOut, localWarehouse.dayOut)
        let freshLocalDayCache = max(local.dayCache, localWarehouse.dayCache)
        let freshLocalWeekIn = max(local.weekIn, localWarehouse.weekIn, freshLocalDayIn)
        let freshLocalWeekOut = max(local.weekOut, localWarehouse.weekOut, freshLocalDayOut)
        let freshLocalWeekCache = max(local.weekCache, localWarehouse.weekCache, freshLocalDayCache)
        return CLIWindowStats(
            dayRuns: max(warehouseAll.dayRuns, freshLocalDayRuns + remote.dayRuns),
            dayIn: max(warehouseAll.dayIn, freshLocalDayIn + remote.dayIn),
            dayOut: max(warehouseAll.dayOut, freshLocalDayOut + remote.dayOut),
            dayCache: max(warehouseAll.dayCache, freshLocalDayCache + remote.dayCache),
            weekIn: max(warehouseAll.weekIn, freshLocalWeekIn + remote.weekIn),
            weekOut: max(warehouseAll.weekOut, freshLocalWeekOut + remote.weekOut),
            weekCache: max(warehouseAll.weekCache, freshLocalWeekCache + remote.weekCache),
            modelsSummary: local.modelsSummary.isEmpty ? warehouseAll.modelsSummary : local.modelsSummary
        )
    }
}

extension LiveDashboardTelemetryReader {
    nonisolated public static func readQuotas(
        magpieQuotasURL: URL,
        claudeFallbackURL: URL,
        kimiUsagesURL: URL? = nil,
        fallbackUsage: CLITokenUsageSnapshot,
        now: Date = Date()
    ) -> RealQuotaSnapshot {
        var claude7d: Double?
        var claude5h: Double?
        var cursorWeekly: Double?
        var grok7d: Double?
        var kimi7d: Double?
        var kimi5h: Double?
        var claudeReset: String?
        var cursorReset: String?
        var grokReset: String?
        var kimiReset: String?
        var claudeReadAt: Date?
        var grokReadAt: Date?
        if let data = try? Data(contentsOf: magpieQuotasURL),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for (key, val) in root {
                let windows = extractWindows(from: val)
                let readAt = extractReadAtDate(from: val)
                if key.hasPrefix("claude") {
                    claudeReadAt = readAt ?? claudeReadAt
                    let isStale = readAt.map { now.timeIntervalSince($0) > 86_400 } ?? false
                    if !isStale {
                        claude7d = windowUsedFraction(in: windows, matching: "7 day") ?? claude7d
                        claude5h = windowUsedFraction(in: windows, matching: "5 hour") ?? claude5h
                        claudeReset = windowResetText(in: windows, matching: "7 day") ?? claudeReset
                    }
                } else if key.hasPrefix("cursor") {
                    cursorWeekly = windowUsedFraction(in: windows, matching: "Weekly") ?? cursorWeekly
                    cursorReset = windowResetText(in: windows, matching: "Weekly") ?? cursorReset
                } else if key.hasPrefix("grok") {
                    grokReadAt = readAt ?? grokReadAt
                    grok7d = windowUsedFraction(in: windows, matching: nil) ?? grok7d
                    grokReset = windowResetText(in: windows, matching: nil) ?? grokReset
                } else if key.hasPrefix("kimi") {
                    kimi7d = windowUsedFraction(in: windows, matching: "7 day")
                        ?? windowUsedFraction(in: windows, matching: nil)
                        ?? kimi7d
                    kimi5h = windowUsedFraction(in: windows, matching: "5 hour") ?? kimi5h
                    kimiReset = windowResetText(in: windows, matching: "7 day")
                        ?? windowResetText(in: windows, matching: nil)
                        ?? kimiReset
                }
            }
        }
        if let kimiUsagesURL,
           let parsedKimi = parseKimiUsagesFile(url: kimiUsagesURL) {
            kimi7d = parsedKimi.sevenDay ?? kimi7d
            kimi5h = parsedKimi.fiveHour ?? kimi5h
            kimiReset = parsedKimi.resetText ?? kimiReset
        }
        if claudeReadAt == nil,
           let fallbackClaude = readClaudeFallbackQuota(url: claudeFallbackURL, fallbackUsage: fallbackUsage, now: now) {
            claude7d = max(claude7d ?? 0, fallbackClaude)
        }
        return RealQuotaSnapshot(
            claudeSevenDayUsedFraction: claude7d, claudeFiveHourUsedFraction: claude5h,
            cursorWeeklyUsedFraction: cursorWeekly, grokSevenDayUsedFraction: grok7d,
            kimiSevenDayUsedFraction: kimi7d, kimiFiveHourUsedFraction: kimi5h,
            claudeResetText: claudeReset, cursorResetText: cursorReset, grokResetText: grokReset,
            kimiResetText: kimiReset, claudeReadAtDate: claudeReadAt, grokReadAtDate: grokReadAt
        )
    }

    nonisolated private static func parseKimiUsagesFile(
        url: URL
    ) -> (sevenDay: Double?, fiveHour: Double?, resetText: String?)? {
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        var sevenDay: Double?
        var fiveHour: Double?
        var resetText: String?

        if let usages = root["usages"] as? [String: Any] {
            if let limit7d = usages["limit_7d"] as? [String: Any] {
                if let ratio = (limit7d["used_ratio"] as? NSNumber)?.doubleValue {
                    sevenDay = min(max(ratio, 0), 1)
                }
                if let rawReset = limit7d["reset_time"] as? String {
                    resetText = formatResetTimestamp(rawReset)
                }
            }
            if let limit5h = usages["limit_5h"] as? [String: Any],
               let ratio = (limit5h["used_ratio"] as? NSNumber)?.doubleValue {
                fiveHour = min(max(ratio, 0), 1)
            }
        }

        if let usage = root["usage"] as? [String: Any] {
            if sevenDay == nil {
                let usedVal = (usage["used"] as? NSNumber)?.doubleValue ?? (usage["used"] as? String).flatMap(Double.init)
                let limitVal = (usage["limit"] as? NSNumber)?.doubleValue ?? (usage["limit"] as? String).flatMap(Double.init)
                if let usedVal, let limitVal, limitVal > 0 {
                    sevenDay = min(max(usedVal / limitVal, 0), 1)
                }
            }
            if resetText == nil, let rawReset = usage["resetTime"] as? String {
                resetText = formatResetTimestamp(rawReset)
            }
        }
        return (sevenDay, fiveHour, resetText)
    }

    nonisolated private static func formatResetTimestamp(_ raw: String) -> String? {
        guard !raw.isEmpty else { return nil }
        if raw.count >= 16 {
            let monthDay = String(raw.dropFirst(5).prefix(5))
            let hm = String(raw.dropFirst(11).prefix(5))
            return "Reset \(monthDay) \(hm)"
        }
        return raw
    }

    nonisolated private static func extractWindows(from rawEntry: Any) -> [[String: Any]] {
        guard let entry = rawEntry as? [String: Any],
              let quota = entry["quota"] as? [String: Any],
              let windows = quota["windows"] as? [[String: Any]] else { return [] }
        return windows
    }

    nonisolated private static func extractReadAtDate(from rawEntry: Any) -> Date? {
        guard let entry = rawEntry as? [String: Any] else { return nil }
        let quota = entry["quota"] as? [String: Any]
        if let raw = (quota?["readAt"] as? String) ?? (entry["at"] as? String) {
            return parseISO8601Date(raw)
        }
        return nil
    }

    nonisolated internal static func parseISO8601Date(_ raw: String) -> Date? {
        let frac = ISO8601DateFormatter()
        frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = frac.date(from: raw) { return d }
        let std = ISO8601DateFormatter()
        std.formatOptions = [.withInternetDateTime]
        return std.date(from: raw)
    }

    nonisolated internal static func localDateString(from raw: String, timeZone: TimeZone = .current) -> String? {
        guard let date = parseISO8601Date(raw) else { return nil }
        return localDateString(from: date, timeZone: timeZone)
    }

    nonisolated internal static func localDateString(from date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    nonisolated internal static func sqliteTimeZoneModifier(for dateString: String, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        let referenceDate = formatter.date(from: dateString) ?? Date()
        let seconds = timeZone.secondsFromGMT(for: referenceDate)
        let sign = seconds >= 0 ? "+" : "-"
        let absolute = abs(seconds)
        return String(format: "%@%02d:%02d", sign, absolute / 3600, (absolute % 3600) / 60)
    }

    nonisolated private static func windowUsedFraction(in windows: [[String: Any]], matching substring: String?) -> Double? {
        for win in windows {
            let name = (win["name"] as? String) ?? ""
            if let substring, !name.contains(substring) { continue }
            if let used = (win["used"] as? NSNumber)?.doubleValue {
                return min(max(used / 100.0, 0), 1)
            }
        }
        return nil
    }

    nonisolated private static func windowResetText(in windows: [[String: Any]], matching substring: String?) -> String? {
        for win in windows {
            let name = (win["name"] as? String) ?? ""
            if let substring, !name.contains(substring) { continue }
            guard let raw = win["resetsAt"] as? String, !raw.isEmpty else { continue }
            return formatResetTimestamp(raw)
        }
        return nil
    }

    nonisolated private static func readClaudeFallbackQuota(url: URL, fallbackUsage: CLITokenUsageSnapshot, now: Date) -> Double? {
        if let data = try? Data(contentsOf: url),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let used = (obj["used_percentage"] as? NSNumber)?.doubleValue {
            if let measuredAt = (obj["measured_at"] as? NSNumber)?.doubleValue {
                let sec = measuredAt > 10_000_000_000 ? measuredAt / 1000.0 : measuredAt
                if now.timeIntervalSince1970 - sec > 86_400 {
                    return nil
                }
            }
            return min(max(used / 100.0, 0), 1)
        }
        if let rem = fallbackUsage.claudeWeeklyRemainingPercent {
            return min(max(Double(100 - rem) / 100.0, 0), 1)
        }
        return nil
    }
}

extension LiveDashboardTelemetryReader {
    struct CLIWindowStats {
        var dayRuns: UInt64 = 0
        var dayIn: UInt64 = 0
        var dayOut: UInt64 = 0
        var dayCache: UInt64 = 0
        var weekIn: UInt64 = 0
        var weekOut: UInt64 = 0
        var weekCache: UInt64 = 0
        var modelsSummary: String = ""
    }

    nonisolated static func sanitizeSQLToken(_ value: String) -> String {
        String(value.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" })
    }

    nonisolated static func openReadOnlySQLite(path: String) -> OpaquePointer? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        var db: OpaquePointer?
        if sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK, let db {
            sqlite3_busy_timeout(db, 120)
            if sqlite3_exec(db, "SELECT 1 FROM sqlite_master LIMIT 1;", nil, nil, nil) == SQLITE_OK {
                return db
            }
            sqlite3_close(db)
        } else if let db {
            sqlite3_close(db)
        }
        var uriDB: OpaquePointer?
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        if sqlite3_open_v2("file:\(encoded)?mode=ro&immutable=1", &uriDB, flags | SQLITE_OPEN_URI, nil) == SQLITE_OK, let uriDB {
            return uriDB
        }
        if let uriDB { sqlite3_close(uriDB) }
        return nil
    }

    nonisolated private static func executeWindowStatsQuery(
        dbURL: URL, sql: String, hasModelsColumn: Bool = true, defaultModels: String = ""
    ) -> CLIWindowStats {
        guard let db = openReadOnlySQLite(path: dbURL.path) else { return CLIWindowStats() }
        defer { sqlite3_close(db) }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            if let stmt { sqlite3_finalize(stmt) }
            return CLIWindowStats()
        }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return CLIWindowStats() }
        let models = hasModelsColumn ? (sqlite3_column_text(stmt, 7).map { String(cString: $0) } ?? "") : defaultModels
        return CLIWindowStats(
            dayRuns: UInt64(max(sqlite3_column_int64(stmt, 0), 0)),
            dayIn: UInt64(max(sqlite3_column_int64(stmt, 1), 0)),
            dayOut: UInt64(max(sqlite3_column_int64(stmt, 2), 0)),
            dayCache: UInt64(max(sqlite3_column_int64(stmt, 3), 0)),
            weekIn: UInt64(max(sqlite3_column_int64(stmt, 4), 0)),
            weekOut: UInt64(max(sqlite3_column_int64(stmt, 5), 0)),
            weekCache: UInt64(max(sqlite3_column_int64(stmt, 6), 0)),
            modelsSummary: models
        )
    }

    nonisolated internal static func epochMillisecondWindowBounds(
        for dateString: String,
        timeZone: TimeZone = .current
    ) -> (sevenDayStartMs: Int64, dayStartMs: Int64, dayEndMs: Int64) {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        let dayStart = formatter.date(from: dateString) ?? Date()
        let cal = formatter.calendar ?? Calendar(identifier: .gregorian)
        let sevenDayStart = cal.date(byAdding: .day, value: -6, to: dayStart) ?? dayStart.addingTimeInterval(-6 * 86_400)
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        return (
            Int64(sevenDayStart.timeIntervalSince1970 * 1000.0),
            Int64(dayStart.timeIntervalSince1970 * 1000.0),
            Int64(dayEnd.timeIntervalSince1970 * 1000.0)
        )
    }

    nonisolated internal static func normalizeHourBucketKey(_ raw: String, timeZone: TimeZone = .current) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count == 16, trimmed[trimmed.index(trimmed.startIndex, offsetBy: 10)] == " " {
            return trimmed
        }
        if let parsed = parseISO8601Date(trimmed) {
            let fmt = DateFormatter()
            fmt.calendar = Calendar(identifier: .gregorian)
            fmt.locale = Locale(identifier: "en_US_POSIX")
            fmt.timeZone = timeZone
            fmt.dateFormat = "yyyy-MM-dd HH:00"
            return fmt.string(from: parsed)
        }
        let normalized = trimmed.replacingOccurrences(of: "T", with: " ")
        if normalized.count >= 13 {
            return String(normalized.prefix(13)) + ":00"
        }
        return normalized
    }

    nonisolated internal static func currentLocalDeviceIDs() -> Set<String> {
        var ids = Set<String>()
        let rawHost = ProcessInfo.processInfo.hostName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawHost.isEmpty {
            ids.insert(rawHost.lowercased())
            if let short = rawHost.split(separator: ".").first {
                ids.insert(String(short).lowercased())
                ids.insert("\(short).local".lowercased())
            }
        }
        if let envHost = ProcessInfo.processInfo.environment["AIDATA_MACHINE_ID"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envHost.isEmpty {
            ids.insert(envHost.lowercased())
        }
        return ids
    }

    nonisolated static func queryRavenCLIStats(dbURL: URL, clientPrefix: String, dateString: String, timeZone: TimeZone = .current) -> CLIWindowStats {
        let safeDate = sanitizeSQLToken(dateString)
        let safePrefix = sanitizeSQLToken(clientPrefix)
        let bounds = epochMillisecondWindowBounds(for: safeDate, timeZone: timeZone)
        let isToday = "timestamp >= \(bounds.dayStartMs) AND timestamp < \(bounds.dayEndMs)"
        let sql = """
        SELECT
            SUM(CASE WHEN \(isToday) THEN 1 ELSE 0 END),
            SUM(CASE WHEN \(isToday) THEN COALESCE(input_tokens,0) ELSE 0 END),
            SUM(CASE WHEN \(isToday) THEN COALESCE(output_tokens,0) ELSE 0 END),
            SUM(CASE WHEN \(isToday) THEN COALESCE(cache_read_tokens,0)+COALESCE(cache_write_tokens,0) ELSE 0 END),
            SUM(COALESCE(input_tokens,0)),
            SUM(COALESCE(output_tokens,0)),
            SUM(COALESCE(cache_read_tokens,0)+COALESCE(cache_write_tokens,0)),
            GROUP_CONCAT(DISTINCT CASE WHEN \(isToday) AND resolved_model != '' THEN resolved_model ELSE NULL END)
        FROM requests WHERE client_name LIKE '\(safePrefix)%'
          AND timestamp >= \(bounds.sevenDayStartMs) AND timestamp < \(bounds.dayEndMs);
        """
        return executeWindowStatsQuery(dbURL: dbURL, sql: sql)
    }

    nonisolated static func queryCopilotSessionStats(dbURL: URL, dateString: String, timeZone: TimeZone = .current) -> CLIWindowStats {
        let safeDate = sanitizeSQLToken(dateString)
        let offset = sqliteTimeZoneModifier(for: safeDate, timeZone: timeZone)
        let localCreatedAt = "date(created_at, '\(offset)')"
        let uncached = "MAX(0, COALESCE(input_tokens, 0) - COALESCE(cache_read_tokens, 0) - COALESCE(cache_write_tokens, 0))"
        let sql = """
        SELECT
            SUM(CASE WHEN \(localCreatedAt) = '\(safeDate)' THEN 1 ELSE 0 END),
            SUM(CASE WHEN \(localCreatedAt) = '\(safeDate)' THEN \(uncached) ELSE 0 END),
            SUM(CASE WHEN \(localCreatedAt) = '\(safeDate)' THEN COALESCE(output_tokens,0) ELSE 0 END),
            SUM(CASE WHEN \(localCreatedAt) = '\(safeDate)' THEN COALESCE(cache_read_tokens,0)+COALESCE(cache_write_tokens,0) ELSE 0 END),
            SUM(CASE WHEN \(localCreatedAt) BETWEEN date('\(safeDate)', '-6 days') AND '\(safeDate)' THEN \(uncached) ELSE 0 END),
            SUM(CASE WHEN \(localCreatedAt) BETWEEN date('\(safeDate)', '-6 days') AND '\(safeDate)' THEN COALESCE(output_tokens,0) ELSE 0 END),
            SUM(CASE WHEN \(localCreatedAt) BETWEEN date('\(safeDate)', '-6 days') AND '\(safeDate)' THEN COALESCE(cache_read_tokens,0)+COALESCE(cache_write_tokens,0) ELSE 0 END),
            GROUP_CONCAT(DISTINCT CASE WHEN \(localCreatedAt) = '\(safeDate)' AND model != '' THEN model ELSE NULL END)
        FROM assistant_usage_events
        WHERE \(localCreatedAt) BETWEEN date('\(safeDate)', '-6 days') AND '\(safeDate)';
        """
        return executeWindowStatsQuery(dbURL: dbURL, sql: sql)
    }

    nonisolated static func queryWarehouseClaudeStats(dbURL: URL, dateString: String, timeZone: TimeZone = .current) -> CLIWindowStats {
        let safeDate = sanitizeSQLToken(dateString)
        let offset = sqliteTimeZoneModifier(for: safeDate, timeZone: timeZone)
        let localTimestamp = "date(ts, '\(offset)')"
        let sql = """
        SELECT
            SUM(CASE WHEN \(localTimestamp) = '\(safeDate)' THEN 1 ELSE 0 END),
            SUM(CASE WHEN \(localTimestamp) = '\(safeDate)' THEN COALESCE(input_tokens,0) ELSE 0 END),
            SUM(CASE WHEN \(localTimestamp) = '\(safeDate)' THEN COALESCE(output_tokens,0) ELSE 0 END),
            SUM(CASE WHEN \(localTimestamp) = '\(safeDate)' THEN COALESCE(cache_read,0)+COALESCE(cache_creation,0) ELSE 0 END),
            SUM(CASE WHEN \(localTimestamp) BETWEEN date('\(safeDate)', '-6 days') AND '\(safeDate)' THEN COALESCE(input_tokens,0) ELSE 0 END),
            SUM(CASE WHEN \(localTimestamp) BETWEEN date('\(safeDate)', '-6 days') AND '\(safeDate)' THEN COALESCE(output_tokens,0) ELSE 0 END),
            SUM(CASE WHEN \(localTimestamp) BETWEEN date('\(safeDate)', '-6 days') AND '\(safeDate)' THEN COALESCE(cache_read,0)+COALESCE(cache_creation,0) ELSE 0 END)
        FROM fact_turn
        WHERE \(localTimestamp) BETWEEN date('\(safeDate)', '-6 days') AND '\(safeDate)';
        """
        return executeWindowStatsQuery(dbURL: dbURL, sql: sql, hasModelsColumn: false, defaultModels: "claude-opus / sonnet")
    }

    struct DeviceTokenStats {
        var byCLI: [DashboardCLIFilter: CLIWindowStats] = [:]
        var localByCLI: [DashboardCLIFilter: CLIWindowStats] = [:]
        var remoteByCLI: [DashboardCLIFilter: CLIWindowStats] = [:]
        var contributions: [DashboardCLIFilter: [DeviceTokenContribution]] = [:]
        var hourlyBuckets: [String: [DashboardCLIFilter: DailyTokenBucket]] = [:]
        var remoteHourlyBuckets: [String: [DashboardCLIFilter: DailyTokenBucket]] = [:]

        var hasRows: Bool { !byCLI.isEmpty }
    }

    nonisolated static func queryDeviceTokenStats(dbURL: URL, dateString: String, localDeviceIDs: Set<String>? = nil) -> DeviceTokenStats {
        let safeDate = sanitizeSQLToken(dateString)
        guard let db = openReadOnlySQLite(path: dbURL.path) else { return DeviceTokenStats() }
        defer { sqlite3_close(db) }
        var result = DeviceTokenStats()
        let localIDs = localDeviceIDs ?? currentLocalDeviceIDs()
        let devicesWithNativeCopilot = queryDevicesWithNativeCopilot(db: db, safeDate: safeDate)
        populateDeviceTokenAggregates(
            &result,
            db: db,
            safeDate: safeDate,
            localIDs: localIDs,
            devicesWithNativeCopilot: devicesWithNativeCopilot
        )
        populateDeviceTokenHourlyBuckets(
            &result,
            db: db,
            safeDate: safeDate,
            localIDs: localIDs,
            devicesWithNativeCopilot: devicesWithNativeCopilot
        )
        return result
    }

    nonisolated private static func queryDevicesWithNativeCopilot(db: OpaquePointer, safeDate: String) -> Set<String> {
        let sql = """
        SELECT DISTINCT device_id FROM fact_device_token_daily
        WHERE device_id != '__all__'
          AND lower(cli) LIKE '%copilot%'
          AND cst_day BETWEEN date('\(safeDate)', '-6 days') AND '\(safeDate)';
        """
        var devices = Set<String>()
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
            defer { sqlite3_finalize(stmt) }
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let ptr = sqlite3_column_text(stmt, 0) {
                    devices.insert(String(cString: ptr))
                }
            }
        }
        return devices
    }

    nonisolated private static func populateDeviceTokenAggregates(
        _ result: inout DeviceTokenStats,
        db: OpaquePointer,
        safeDate: String,
        localIDs: Set<String>,
        devicesWithNativeCopilot: Set<String>
    ) {
        let aggregateSQL = """
        SELECT device_id, machine_alias, cli,
               SUM(CASE WHEN cst_day = '\(safeDate)' THEN input_tokens ELSE 0 END),
               SUM(CASE WHEN cst_day = '\(safeDate)' THEN output_tokens ELSE 0 END),
               SUM(CASE WHEN cst_day = '\(safeDate)' THEN cache_read + cache_write ELSE 0 END),
               SUM(CASE WHEN cst_day = '\(safeDate)' THEN invocations ELSE 0 END),
               SUM(input_tokens), SUM(output_tokens), SUM(cache_read + cache_write), SUM(invocations),
               SUM(total_tokens)
        FROM fact_device_token_daily
        WHERE device_id != '__all__'
          AND cst_day BETWEEN date('\(safeDate)', '-6 days') AND '\(safeDate)'
        GROUP BY device_id, machine_alias, cli;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, aggregateSQL, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        struct DeviceAccumulator {
            var id: String
            var alias: String
            var day: UInt64 = 0
            var period: UInt64 = 0
        }
        var perDevice: [DashboardCLIFilter: [String: DeviceAccumulator]] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let devicePtr = sqlite3_column_text(stmt, 0), let cliPtr = sqlite3_column_text(stmt, 2) else { continue }
            let rawCLI = String(cString: cliPtr)
            guard let cli = deviceCLI(rawCLI) else { continue }
            let deviceID = String(cString: devicePtr)
            if cli == .copilot, rawCLI.lowercased().contains("magpie"), devicesWithNativeCopilot.contains(deviceID) {
                continue
            }
            let alias = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? deviceID
            let rowStats = CLIWindowStats(
                dayRuns: UInt64(max(sqlite3_column_int64(stmt, 6), 0)),
                dayIn: UInt64(max(sqlite3_column_int64(stmt, 3), 0)),
                dayOut: UInt64(max(sqlite3_column_int64(stmt, 4), 0)),
                dayCache: UInt64(max(sqlite3_column_int64(stmt, 5), 0)),
                weekIn: UInt64(max(sqlite3_column_int64(stmt, 7), 0)),
                weekOut: UInt64(max(sqlite3_column_int64(stmt, 8), 0)),
                weekCache: UInt64(max(sqlite3_column_int64(stmt, 9), 0))
            )
            let periodTokens = UInt64(max(sqlite3_column_int64(stmt, 11), 0))
            accumulateWindowStats(&result.byCLI[cli, default: CLIWindowStats()], adding: rowStats)
            if localIDs.contains(deviceID.lowercased()) {
                accumulateWindowStats(&result.localByCLI[cli, default: CLIWindowStats()], adding: rowStats)
            } else {
                accumulateWindowStats(&result.remoteByCLI[cli, default: CLIWindowStats()], adding: rowStats)
            }
            let existingDevice = perDevice[cli]?[deviceID] ?? DeviceAccumulator(id: deviceID, alias: alias)
            perDevice[cli, default: [:]][deviceID] = DeviceAccumulator(
                id: deviceID,
                alias: alias.isEmpty ? existingDevice.alias : alias,
                day: existingDevice.day + rowStats.dayIn + rowStats.dayOut,
                period: existingDevice.period + periodTokens
            )
        }
        for (cli, deviceMap) in perDevice {
            let devices = Array(deviceMap.values)
            let total = devices.reduce(UInt64(0)) { $0 + $1.period }
            result.contributions[cli] = devices.map { device in
                DeviceTokenContribution(
                    id: "device-\(cli.rawValue)-\(device.id)", deviceID: device.id, machineAlias: device.alias,
                    todayTokens: device.day, periodTokens: device.period,
                    shareFraction: total > 0 ? Double(device.period) / Double(total) : 0
                )
            }.sorted { $0.periodTokens != $1.periodTokens ? $0.periodTokens > $1.periodTokens : $0.deviceID < $1.deviceID }
        }
    }

    nonisolated private static func accumulateWindowStats(_ target: inout CLIWindowStats, adding delta: CLIWindowStats) {
        target.dayRuns += delta.dayRuns
        target.dayIn += delta.dayIn
        target.dayOut += delta.dayOut
        target.dayCache += delta.dayCache
        target.weekIn += delta.weekIn
        target.weekOut += delta.weekOut
        target.weekCache += delta.weekCache
    }

    nonisolated private static func populateDeviceTokenHourlyBuckets(
        _ result: inout DeviceTokenStats,
        db: OpaquePointer,
        safeDate: String,
        localIDs: Set<String>,
        devicesWithNativeCopilot: Set<String>
    ) {
        let hourlySQL = """
        SELECT device_id, hour_bucket, cli, SUM(input_tokens), SUM(output_tokens), SUM(cache_read + cache_write), SUM(invocations)
        FROM fact_device_token_daily
        WHERE device_id != '__all__'
          AND cst_day BETWEEN date('\(safeDate)', '-6 days') AND '\(safeDate)'
        GROUP BY device_id, hour_bucket, cli;
        """
        var hourlyStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, hourlySQL, -1, &hourlyStmt, nil) == SQLITE_OK, let hourlyStmt else { return }
        defer { sqlite3_finalize(hourlyStmt) }
        while sqlite3_step(hourlyStmt) == SQLITE_ROW {
            guard let devPtr = sqlite3_column_text(hourlyStmt, 0),
                  let hourPtr = sqlite3_column_text(hourlyStmt, 1),
                  let cliPtr = sqlite3_column_text(hourlyStmt, 2) else { continue }
            let deviceID = String(cString: devPtr)
            let rawCLI = String(cString: cliPtr)
            guard let cli = deviceCLI(rawCLI) else { continue }
            if cli == .copilot, rawCLI.lowercased().contains("magpie"), devicesWithNativeCopilot.contains(deviceID) {
                continue
            }
            let hourKey = normalizeHourBucketKey(String(cString: hourPtr))
            let inTok = UInt64(max(sqlite3_column_int64(hourlyStmt, 3), 0))
            let outTok = UInt64(max(sqlite3_column_int64(hourlyStmt, 4), 0))
            let cacheTok = UInt64(max(sqlite3_column_int64(hourlyStmt, 5), 0))
            let runs = Int(max(sqlite3_column_int64(hourlyStmt, 6), 0))
            let existing = result.hourlyBuckets[hourKey]?[cli] ?? DailyTokenBucket()
            result.hourlyBuckets[hourKey, default: [:]][cli] = DailyTokenBucket(
                input: existing.input + inTok, output: existing.output + outTok,
                cache: existing.cache + cacheTok, runs: existing.runs + runs
            )
            if !localIDs.contains(deviceID.lowercased()) {
                let remExisting = result.remoteHourlyBuckets[hourKey]?[cli] ?? DailyTokenBucket()
                result.remoteHourlyBuckets[hourKey, default: [:]][cli] = DailyTokenBucket(
                    input: remExisting.input + inTok, output: remExisting.output + outTok,
                    cache: remExisting.cache + cacheTok, runs: remExisting.runs + runs
                )
            }
        }
    }

    nonisolated private static func deviceCLI(_ raw: String) -> DashboardCLIFilter? {
        let value = raw.lowercased()
        if value.contains("claude") || value == "cc" { return .claude }
        if value.contains("codex") { return .codex }
        if value.contains("copilot") || value.contains("magpie") { return .copilot }
        if value.contains("kimi") { return .kimi }
        return nil
    }

    public struct KimiTelemetryStats: Sendable, Equatable {
        public var dayTokens: UInt64 = 0
        public var dayRuns: UInt64 = 0
        public var weekTokens: UInt64 = 0
        public var isQuotaExhausted: Bool = false
        public var latestCompletedTimestamp: Double = 0
        public var dailyBuckets: [String: (tokens: UInt64, runs: Int)] = [:]

        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.dayTokens == rhs.dayTokens
                && lhs.dayRuns == rhs.dayRuns
                && lhs.weekTokens == rhs.weekTokens
                && lhs.isQuotaExhausted == rhs.isQuotaExhausted
                && lhs.latestCompletedTimestamp == rhs.latestCompletedTimestamp
        }
    }

    @MainActor
    public static func queryKimiStats(homeURL: URL, dateString: String, timeZone: TimeZone = .current) -> KimiTelemetryStats {
        computeKimiStats(
            homeURL: homeURL,
            dateString: dateString,
            timeZone: timeZone,
            cachedKey: &DashboardTelemetryMainActorCache.cachedKimiKey,
            cachedStats: &DashboardTelemetryMainActorCache.cachedKimiStats
        )
    }

    nonisolated internal static func computeKimiStats(
        homeURL: URL,
        dateString: String,
        timeZone: TimeZone = .current,
        cachedKey: inout String?,
        cachedStats: inout KimiTelemetryStats?
    ) -> KimiTelemetryStats {
        let kimiRoot = homeURL.appendingPathComponent(".kimi-code")
        let indexURL = kimiRoot.appendingPathComponent("session_index.jsonl")
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: indexURL.path),
              let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 else {
            return KimiTelemetryStats()
        }
        let cacheKey = "\(homeURL.path)-\(dateString)-\(timeZone.identifier)-\(Int(mtime))"
        if cachedKey == cacheKey, let cached = cachedStats {
            return cached
        }
        guard let indexText = try? String(contentsOf: indexURL, encoding: .utf8) else {
            return KimiTelemetryStats()
        }
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = timeZone
        fmt.dateFormat = "yyyy-MM-dd"
        let hrFmt = DateFormatter()
        hrFmt.calendar = fmt.calendar
        hrFmt.locale = fmt.locale
        hrFmt.timeZone = fmt.timeZone
        hrFmt.dateFormat = "yyyy-MM-dd HH:00"
        let targetDate = fmt.date(from: dateString) ?? Date()
        let cutoffSec = targetDate.timeIntervalSince1970 - 6.0 * 86_400.0
        let endSec = targetDate.timeIntervalSince1970 + 86_400.0

        var buckets: [String: (tokens: UInt64, runs: Int)] = [:]
        var latestExhaustedTs: Double = 0
        var latestCompletedTs: Double = 0

        for line in indexText.split(separator: "\n") {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let sessionDir = obj["sessionDir"] as? String else { continue }
            let wireURL = URL(fileURLWithPath: sessionDir).appendingPathComponent("agents/main/wire.jsonl")
            guard let wAttrs = try? FileManager.default.attributesOfItem(atPath: wireURL.path),
                  let wMtime = (wAttrs[.modificationDate] as? Date)?.timeIntervalSince1970,
                  wMtime >= cutoffSec,
                  let wireText = try? String(contentsOf: wireURL, encoding: .utf8) else { continue }
            var sessionLastExhausted = 0.0
            var sessionLastCompleted = 0.0
            for wLine in wireText.split(separator: "\n") {
                if wLine.contains("APIProviderQuotaExhaustedError") {
                    if let wData = wLine.data(using: .utf8),
                       let rec = try? JSONSerialization.jsonObject(with: wData) as? [String: Any],
                       let tsMs = (rec["time"] as? NSNumber)?.doubleValue {
                        sessionLastExhausted = max(sessionLastExhausted, tsMs / 1000.0)
                    } else {
                        sessionLastExhausted = max(sessionLastExhausted, wMtime)
                    }
                } else if wLine.contains("\"prompt.completed\"") {
                    if let wData = wLine.data(using: .utf8),
                       let rec = try? JSONSerialization.jsonObject(with: wData) as? [String: Any],
                       let tsMs = (rec["time"] as? NSNumber)?.doubleValue {
                        sessionLastCompleted = max(sessionLastCompleted, tsMs / 1000.0)
                    } else {
                        sessionLastCompleted = max(sessionLastCompleted, wMtime + 0.001)
                    }
                }
                if wLine.contains("token_counting.turn_recorded") {
                    guard let wData = wLine.data(using: .utf8),
                          let rec = try? JSONSerialization.jsonObject(with: wData) as? [String: Any],
                          let tok = (rec["tokens"] as? NSNumber)?.uint64Value,
                          let tsMs = (rec["time"] as? NSNumber)?.doubleValue else { continue }
                    let sec = tsMs / 1000.0
                    guard sec >= cutoffSec && sec <= endSec else { continue }
                    let hrStr = hrFmt.string(from: Date(timeIntervalSince1970: sec))
                    let prev = buckets[hrStr] ?? (0, 0)
                    buckets[hrStr] = (prev.tokens + tok, prev.runs + 1)
                }
            }
            latestExhaustedTs = max(latestExhaustedTs, sessionLastExhausted)
            latestCompletedTs = max(latestCompletedTs, sessionLastCompleted)
        }

        let dayStat = buckets.reduce((tokens: UInt64(0), runs: 0)) { acc, pair in
            pair.key.hasPrefix(dateString) ? (acc.tokens + pair.value.tokens, acc.runs + pair.value.runs) : acc
        }
        let weekTok = buckets.values.reduce(UInt64(0)) { $0 + $1.tokens }
        let isExhausted = latestExhaustedTs > 0 && latestExhaustedTs > latestCompletedTs
        let stats = KimiTelemetryStats(
            dayTokens: dayStat.tokens,
            dayRuns: UInt64(dayStat.runs),
            weekTokens: weekTok,
            isQuotaExhausted: isExhausted,
            latestCompletedTimestamp: latestCompletedTs,
            dailyBuckets: buckets
        )
        cachedKey = cacheKey
        cachedStats = stats
        return stats
    }

    struct DailyTokenBucket {
        var input: UInt64 = 0
        var output: UInt64 = 0
        var cache: UInt64 = 0
        var runs: Int = 0
        var total: UInt64 { input + output + cache }
    }

    struct GrokTelemetryStats {
        var dayActiveTokens: UInt64 = 0
        var dayCacheTokens: UInt64 = 0
        var dayRuns: UInt64 = 0
        var weekTotalTokens: UInt64 = 0
        var dayCostUSD: Double = 0.0
        var weekCostUSD: Double = 0.0
        var modelsSummary: String = ""
        var dailyBuckets: [String: DailyTokenBucket] = [:]
    }

    nonisolated static func queryGrokStats(homeURL: URL, ravenURL: URL, dateString: String, timeZone: TimeZone = .current) -> GrokTelemetryStats {
        let ravenStats = queryRavenCLIStats(dbURL: ravenURL, clientPrefix: "grok", dateString: dateString, timeZone: timeZone)
        var stats = GrokTelemetryStats(
            dayActiveTokens: ravenStats.dayIn + ravenStats.dayOut,
            dayCacheTokens: ravenStats.dayCache,
            dayRuns: ravenStats.dayRuns,
            weekTotalTokens: ravenStats.weekIn + ravenStats.weekOut + ravenStats.weekCache,
            modelsSummary: ravenStats.modelsSummary
        )
        let sessionsRoot = homeURL.appendingPathComponent(".grok/sessions")
        guard let enumerator = FileManager.default.enumerator(
            at: sessionsRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return stats
        }
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = timeZone
        fmt.dateFormat = "yyyy-MM-dd"
        let hrFmt = DateFormatter()
        hrFmt.calendar = fmt.calendar
        hrFmt.locale = fmt.locale
        hrFmt.timeZone = fmt.timeZone
        hrFmt.dateFormat = "yyyy-MM-dd HH:00"
        let targetDate = fmt.date(from: dateString) ?? Date()
        let cutoffSec = targetDate.timeIntervalSince1970 - 6.0 * 86_400.0
        let endSec = targetDate.timeIntervalSince1970 + 86_400.0

        var models = Set<String>()
        for case let fileURL as URL in enumerator where fileURL.lastPathComponent == "usage.json" {
            guard let data = try? Data(contentsOf: fileURL),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let turns = obj["turns"] as? [[String: Any]] else { continue }
            for turn in turns {
                guard let endedAt = turn["endedAt"] as? String,
                      let date = parseISO8601Date(endedAt) else { continue }
                let sec = date.timeIntervalSince1970
                guard sec >= cutoffSec && sec <= endSec else { continue }
                let inTok = (turn["inputTokens"] as? NSNumber)?.uint64Value ?? 0
                let outTok = (turn["outputTokens"] as? NSNumber)?.uint64Value ?? 0
                let cacheTok = ((turn["cachedReadTokens"] as? NSNumber)?.uint64Value ?? 0)
                    + ((turn["cacheCreationTokens"] as? NSNumber)?.uint64Value ?? 0)
                let calls = max((turn["modelCalls"] as? NSNumber)?.intValue ?? 1, 1)
                if let modelId = turn["primaryModelId"] as? String, !modelId.isEmpty {
                    models.insert(modelId)
                }
                let hrKey = hrFmt.string(from: date)
                let prev = stats.dailyBuckets[hrKey] ?? DailyTokenBucket()
                stats.dailyBuckets[hrKey] = DailyTokenBucket(
                    input: prev.input + inTok,
                    output: prev.output + outTok,
                    cache: prev.cache + cacheTok,
                    runs: prev.runs + calls
                )
                stats.weekTotalTokens += inTok + outTok + cacheTok
                if hrKey.hasPrefix(dateString) {
                    stats.dayActiveTokens += inTok + outTok
                    stats.dayCacheTokens += cacheTok
                    stats.dayRuns += UInt64(calls)
                }
            }
        }
        if stats.modelsSummary.isEmpty && !models.isEmpty {
            stats.modelsSummary = models.sorted().joined(separator: " / ")
        }
        return stats
    }

    nonisolated static func querySevenDayTrends(
        ravenURL: URL, copilotURL: URL, warehouseURL: URL, dateString: String,
        kimiDailyBuckets: [String: (tokens: UInt64, runs: Int)] = [:],
        grokDailyBuckets: [String: DailyTokenBucket] = [:],
        fallbackEntries: [CLICostQuotaEntry],
        timeZone: TimeZone = .current
    ) -> [TrendDataPoint] {
        let safeDate = sanitizeSQLToken(dateString)
        let hrFmt = DateFormatter()
        hrFmt.calendar = Calendar(identifier: .gregorian)
        hrFmt.locale = Locale(identifier: "en_US_POSIX")
        hrFmt.timeZone = timeZone
        hrFmt.dateFormat = "yyyy-MM-dd HH:mm"

        var bucketMap: [String: [DashboardCLIFilter: DailyTokenBucket]] = [:]
        let deviceTrendStats = queryDeviceTokenStats(dbURL: warehouseURL, dateString: dateString)
        for (rawHrKey, stat) in kimiDailyBuckets where stat.tokens > 0 {
            let hrKey = normalizeHourBucketKey(rawHrKey, timeZone: timeZone)
            let inTok = UInt64(Double(stat.tokens) * 0.85)
            bucketMap[hrKey, default: [:]][.kimi] = DailyTokenBucket(input: inTok, output: stat.tokens - inTok, cache: 0, runs: stat.runs)
        }
        for (rawHrKey, stat) in grokDailyBuckets where stat.total > 0 {
            let hrKey = normalizeHourBucketKey(rawHrKey, timeZone: timeZone)
            bucketMap[hrKey, default: [:]][.grok] = stat
        }
        populateRavenTrendBuckets(&bucketMap, ravenURL: ravenURL, safeDate: safeDate, timeZone: timeZone)
        populateCopilotTrendBuckets(&bucketMap, copilotURL: copilotURL, safeDate: safeDate, timeZone: timeZone)
        for (rawHour, cliBuckets) in deviceTrendStats.hourlyBuckets {
            let hour = normalizeHourBucketKey(rawHour, timeZone: timeZone)
            let remoteBuckets = deviceTrendStats.remoteHourlyBuckets[hour] ?? [:]
            for (cli, warehouseBucket) in cliBuckets {
                let localBucket = bucketMap[hour]?[cli] ?? DailyTokenBucket()
                let remoteBucket = remoteBuckets[cli] ?? DailyTokenBucket()
                let combinedTotal = localBucket.total + remoteBucket.total
                if combinedTotal >= warehouseBucket.total && localBucket.total > 0 {
                    bucketMap[hour, default: [:]][cli] = DailyTokenBucket(
                        input: localBucket.input + remoteBucket.input,
                        output: localBucket.output + remoteBucket.output,
                        cache: localBucket.cache + remoteBucket.cache,
                        runs: localBucket.runs + remoteBucket.runs
                    )
                } else if warehouseBucket.total > localBucket.total {
                    bucketMap[hour, default: [:]][cli] = warehouseBucket
                }
            }
        }

        var points: [TrendDataPoint] = []
        for hrKey in bucketMap.keys.sorted() {
            guard let cliDict = bucketMap[hrKey] else { continue }
            let parsedDate = hrFmt.date(from: hrKey)
            for cli in [DashboardCLIFilter.copilot, .codex, .claude, .kimi, .grok, .deepseek] {
                guard let stat = cliDict[cli], stat.total > 0 else { continue }
                points.append(
                    TrendDataPoint(
                        id: "trend-\(hrKey)-\(cli.rawValue)", bucketLabel: hrKey, category: cli.rawValue,
                        cliFilter: cli, invocations: stat.runs, successRate: 0.99, costUSD: 0,
                        totalTokens: stat.total, inputTokens: stat.input, outputTokens: stat.output,
                        cacheTokens: stat.cache, bucketDate: parsedDate
                    )
                )
            }
        }
        return points.isEmpty ? DashboardWorkspaceStore.deriveTrendPoints(from: fallbackEntries) : points
    }

    nonisolated private static func populateRavenTrendBuckets(
        _ bucketMap: inout [String: [DashboardCLIFilter: DailyTokenBucket]],
        ravenURL: URL, safeDate: String, timeZone: TimeZone
    ) {
        guard let db = openReadOnlySQLite(path: ravenURL.path) else { return }
        defer { sqlite3_close(db) }
        let offset = sqliteTimeZoneModifier(for: safeDate, timeZone: timeZone)
        let bounds = epochMillisecondWindowBounds(for: safeDate, timeZone: timeZone)
        let sql = """
        SELECT strftime('%Y-%m-%d %H:00', timestamp/1000, 'unixepoch', '\(offset)') as hr,
               CASE WHEN client_name LIKE 'codex%' THEN 'codex'
                    WHEN client_name LIKE 'claude%' THEN 'claude'
                    WHEN client_name LIKE 'grok%' THEN 'grok'
                    WHEN client_name LIKE 'deepseek%' THEN 'deepseek'
                    ELSE 'copilot' END as cli_kind,
               SUM(COALESCE(input_tokens,0)), SUM(COALESCE(output_tokens,0)),
               SUM(COALESCE(cache_read_tokens,0)+COALESCE(cache_write_tokens,0)), COUNT(*)
        FROM requests
        WHERE timestamp >= \(bounds.sevenDayStartMs) AND timestamp < \(bounds.dayEndMs)
        GROUP BY hr, cli_kind;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let hrPtr = sqlite3_column_text(stmt, 0), let kindPtr = sqlite3_column_text(stmt, 1) else { continue }
            let hrKey = normalizeHourBucketKey(String(cString: hrPtr), timeZone: timeZone)
            let kind = String(cString: kindPtr)
            let cli: DashboardCLIFilter = kind == "codex" ? .codex
                : (kind == "claude" ? .claude : (kind == "grok" ? .grok : (kind == "deepseek" ? .deepseek : .copilot)))
            let inTok = UInt64(max(sqlite3_column_int64(stmt, 2), 0))
            let outTok = UInt64(max(sqlite3_column_int64(stmt, 3), 0))
            let cacheTok = UInt64(max(sqlite3_column_int64(stmt, 4), 0))
            let runs = Int(max(sqlite3_column_int64(stmt, 5), 0))
            let existing = bucketMap[hrKey]?[cli] ?? DailyTokenBucket()
            bucketMap[hrKey, default: [:]][cli] = DailyTokenBucket(
                input: existing.input + inTok,
                output: existing.output + outTok,
                cache: existing.cache + cacheTok,
                runs: existing.runs + runs
            )
        }
    }

    nonisolated private static func populateCopilotTrendBuckets(
        _ bucketMap: inout [String: [DashboardCLIFilter: DailyTokenBucket]],
        copilotURL: URL, safeDate: String, timeZone: TimeZone
    ) {
        guard let db = openReadOnlySQLite(path: copilotURL.path) else { return }
        defer { sqlite3_close(db) }
        let offset = sqliteTimeZoneModifier(for: safeDate, timeZone: timeZone)
        let localCreatedAt = "date(created_at, '\(offset)')"
        let uncached = "MAX(0, COALESCE(input_tokens, 0) - COALESCE(cache_read_tokens, 0) - COALESCE(cache_write_tokens, 0))"
        let sql = """
        SELECT strftime('%Y-%m-%d %H:00', created_at, '\(offset)') as hr,
               SUM(\(uncached)), SUM(COALESCE(output_tokens,0)),
               SUM(COALESCE(cache_read_tokens,0)+COALESCE(cache_write_tokens,0)), COUNT(*)
        FROM assistant_usage_events
        WHERE \(localCreatedAt) BETWEEN date('\(safeDate)', '-6 days') AND '\(safeDate)'
        GROUP BY hr;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        var hasCopilotSessionRows = false
        var copilotBuckets: [String: DailyTokenBucket] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let hrPtr = sqlite3_column_text(stmt, 0) else { continue }
            let hrKey = normalizeHourBucketKey(String(cString: hrPtr), timeZone: timeZone)
            let inTok = UInt64(max(sqlite3_column_int64(stmt, 1), 0))
            let outTok = UInt64(max(sqlite3_column_int64(stmt, 2), 0))
            let cacheTok = UInt64(max(sqlite3_column_int64(stmt, 3), 0))
            let runs = Int(max(sqlite3_column_int64(stmt, 4), 0))
            if (inTok + outTok + cacheTok) > 0 {
                hasCopilotSessionRows = true
                copilotBuckets[hrKey] = DailyTokenBucket(input: inTok, output: outTok, cache: cacheTok, runs: runs)
            }
        }
        if hasCopilotSessionRows {
            // Native Copilot session-store is authoritative on this machine; replace local Magpie proxy buckets
            // so the same Copilot session turns are never double-counted into .copilot.
            for key in Array(bucketMap.keys) {
                bucketMap[key]?.removeValue(forKey: .copilot)
            }
            for (hrKey, stat) in copilotBuckets {
                bucketMap[hrKey, default: [:]][.copilot] = stat
            }
        }
    }

    @MainActor
    static func queryRealRankings(
        ravenURL: URL, copilotURL: URL, dateString: String, fallbackEntries: [CLICostQuotaEntry], timeZone: TimeZone = .current
    ) -> [AgentRankingRow] {
        var rows: [AgentRankingRow] = []
        let safeDate = sanitizeSQLToken(dateString)
        let homeURL = ravenURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let magpieUsageURL = homeURL.appendingPathComponent(".config/magpie/usage.jsonl")
        let cindyDirURL = homeURL.appendingPathComponent("Library/Application Support/CindyGlobal")
        appendMagpieRoleRankingRows(&rows, magpieURL: magpieUsageURL, datePrefix: safeDate, timeZone: timeZone)
        appendCopilotSessionRankingRows(&rows, copilotURL: copilotURL, safeDate: safeDate, timeZone: timeZone)
        appendCindyRankingRows(&rows, cindyDirURL: cindyDirURL, safeDate: safeDate)
        appendRavenRankingRows(&rows, ravenURL: ravenURL, safeDate: safeDate, timeZone: timeZone)
        appendFallbackChannelRows(&rows, fallbackEntries: fallbackEntries)
        rows.sort { $0.totalTokens != $1.totalTokens ? $0.totalTokens > $1.totalTokens : $0.runs > $1.runs }
        return rows.isEmpty ? DashboardWorkspaceStore.deriveRankingRows(from: fallbackEntries) : Array(rows.prefix(12))
    }

    private struct RoleModelStat {
        var role: String = ""
        var model: String = ""
        var cli: DashboardCLIFilter = .copilot
        var calls: Int = 0
        var turns: Int = 0
        var tokens: UInt64 = 0
        var okCount: Int = 0
        var totalMs: Double = 0
    }

    public static func readTailLines(of fileURL: URL, maxBytes: Int = 524_288) -> String {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return "" }
        defer { try? handle.close() }
        let fileSize = (try? handle.seekToEnd()) ?? 0
        guard fileSize > 0 else { return "" }
        let limit = UInt64(max(maxBytes, 1))
        let startOffset = fileSize > limit ? (fileSize - limit) : 0
        try? handle.seek(toOffset: startOffset)
        guard let data = try? handle.readToEnd(), !data.isEmpty,
              let decoded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return "" }
        if startOffset > 0, let newlineIdx = decoded.firstIndex(of: "\n") {
            return String(decoded[decoded.index(after: newlineIdx)...])
        }
        return decoded
    }

    private static func fileCacheSignature(for fileURL: URL) -> String {
        guard !isCloudDocsPath(fileURL),
              let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path) else {
            return "\(fileURL.path)-missing"
        }
        let mtime = Int((attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)
        let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        return "\(fileURL.path)-\(mtime)-\(size)"
    }

    @MainActor
    private static func appendMagpieRoleRankingRows(
        _ rows: inout [AgentRankingRow], magpieURL: URL, datePrefix: String, timeZone: TimeZone
    ) {
        let cacheKey = "\(fileCacheSignature(for: magpieURL))-\(datePrefix)-\(timeZone.identifier)"
        if DashboardTelemetryMainActorCache.cachedMagpieRankingKey == cacheKey,
           let cached = DashboardTelemetryMainActorCache.cachedMagpieRankingRows {
            rows.append(contentsOf: cached)
            return
        }
        let text = readTailLines(of: magpieURL)
        guard !text.isEmpty else { return }
        var map: [String: RoleModelStat] = [:]
        for line in text.split(separator: "\n") {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ts = obj["t"] as? String,
                  localDateString(from: ts, timeZone: timeZone) == datePrefix else { continue }
            let req = (obj["req"] as? String) ?? ""
            let model = (obj["served"] as? String) ?? (obj["model"] as? String) ?? ""
            let agent = (obj["agent"] as? String) ?? "copilot"
            guard !model.isEmpty, model != "microsoft-decision-1", req != "router" else { continue }
            let inT = (obj["in"] as? NSNumber)?.uint64Value ?? 0
            let outT = (obj["out"] as? NSNumber)?.uint64Value ?? 0
            let crT = (obj["cache_read"] as? NSNumber)?.uint64Value ?? 0
            let cwT = (obj["cache_write"] as? NSNumber)?.uint64Value ?? 0
            let tok = inT + outT + crT + cwT
            let status = (obj["status"] as? NSNumber)?.intValue ?? 0
            let ms = (obj["ms"] as? NSNumber)?.doubleValue ?? 0
            let isStop = ((obj["stop"] as? String) ?? "") == "stop"
            let role: String = req.contains("steering") ? "M1 · Steering (TL)"
                : (req.contains("coding-escalated") ? "M1 · Writer (Escalated)"
                : (req.contains("coding") ? "M1 · Writer"
                : (req.contains("review") ? "M1 · Reviewer" : "M2 · Dispatcher (CLI)")))
            let cli: DashboardCLIFilter = agent.contains("codex") ? .codex : (agent.contains("claude") ? .claude : .copilot)
            let key = "\(role)|\(model)|\(cli.rawValue)"
            var cur = map[key] ?? RoleModelStat(role: role, model: model, cli: cli)
            cur.calls += 1
            if isStop { cur.turns += 1 }
            cur.tokens += tok
            if (200...299).contains(status) { cur.okCount += 1 }
            cur.totalMs += ms
            map[key] = cur
        }
        var built: [AgentRankingRow] = []
        for (key, s) in map where s.tokens > 0 {
            let avgSec = max((s.totalMs / Double(max(s.calls, 1))) / 1000.0, 0.1)
            let okRate = Double(s.okCount) / Double(max(s.calls, 1))
            built.append(
                AgentRankingRow(
                    id: "magpie-\(key)", agentName: s.role, modelName: s.model,
                    cliFilter: s.cli, providerName: s.cli.rawValue,
                    runs: s.calls, totalTokens: s.tokens, successRate: okRate, avgDurationSeconds: avgSec, costUSD: 0,
                    detailSummary: "\(s.role) · \(s.model) (\(s.cli.rawValue)) · \(max(s.turns, 1)) turns / \(s.calls) API calls · \(DashboardTokenFormatter.compact(s.tokens)) tok",
                    recentIssue: nil
                )
            )
        }
        DashboardTelemetryMainActorCache.cachedMagpieRankingKey = cacheKey
        DashboardTelemetryMainActorCache.cachedMagpieRankingRows = built
        rows.append(contentsOf: built)
    }

    private static func appendRavenRankingRows(
        _ rows: inout [AgentRankingRow], ravenURL: URL, safeDate: String, timeZone: TimeZone
    ) {
        guard let db = openReadOnlySQLite(path: ravenURL.path) else { return }
        defer { sqlite3_close(db) }
        let bounds = epochMillisecondWindowBounds(for: safeDate, timeZone: timeZone)
        let sql = """
        SELECT
            CASE WHEN client_name LIKE 'codex_exec%' THEN 'M1 · Writer (codex_exec)'
                 WHEN client_name LIKE 'codex-tui%' THEN 'M2 · Dispatcher (Codex)'
                 WHEN client_name LIKE 'codex_cli_rs%' THEN 'M2 · Dispatcher (Codex)'
                 WHEN client_name LIKE 'claude%' THEN 'M1 · Steering (Claude)'
                 ELSE 'M1 · Worker' END as role_group,
            CASE WHEN client_name LIKE 'codex%' THEN 'codex'
                 WHEN client_name LIKE 'claude%' THEN 'claude' ELSE 'copilot' END as cli_kind,
            COALESCE(NULLIF(resolved_model, ''), NULLIF(model, ''), 'default') as effective_model,
            COUNT(*) as runs,
            SUM(COALESCE(input_tokens,0)), SUM(COALESCE(output_tokens,0)),
            SUM(COALESCE(cache_read_tokens,0)+COALESCE(cache_write_tokens,0)),
            AVG(latency_ms) / 1000.0,
            1.0 * SUM(CASE WHEN status_code BETWEEN 200 AND 299 THEN 1 ELSE 0 END) / COUNT(*)
        FROM requests
        WHERE timestamp >= \(bounds.dayStartMs) AND timestamp < \(bounds.dayEndMs)
          AND client_name NOT LIKE 'magpie%'
          AND COALESCE(NULLIF(resolved_model, ''), NULLIF(model, ''), '') NOT LIKE 'group/%'
        GROUP BY role_group, effective_model
        HAVING (SUM(COALESCE(input_tokens,0)) + SUM(COALESCE(output_tokens,0)) + SUM(COALESCE(cache_read_tokens,0)+COALESCE(cache_write_tokens,0))) > 0
        ORDER BY runs DESC LIMIT 10;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        let preRavenRows = rows
        while sqlite3_step(stmt) == SQLITE_ROW {
            let role = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? "M1 · Worker"
            let kind = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? "copilot"
            let model = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? "default"
            let runs = Int(max(sqlite3_column_int64(stmt, 3), 0))
            let inTok = UInt64(max(sqlite3_column_int64(stmt, 4), 0))
            let outTok = UInt64(max(sqlite3_column_int64(stmt, 5), 0))
            let cacheTok = UInt64(max(sqlite3_column_int64(stmt, 6), 0))
            let avgSec = max(sqlite3_column_double(stmt, 7), 0.1)
            let okRate = min(max(sqlite3_column_double(stmt, 8), 0), 1)
            let cliFilter: DashboardCLIFilter = kind == "codex" ? .codex : (kind == "claude" ? .claude : .copilot)
            let totalTok = inTok + outTok + cacheTok
            guard runs > 0,
                  !preRavenRows.contains(where: { $0.cliFilter == cliFilter && $0.modelName == model }),
                  !rows.contains(where: { $0.agentName == role && $0.cliFilter == cliFilter && $0.modelName == model }) else { continue }
            let providerName = cliFilter.rawValue
            let cost = computeCostUSD(input: inTok, output: outTok, cache: cacheTok, inRate: 1.25, outRate: 10.0, cacheRate: 0.125)
            rows.append(
                AgentRankingRow(
                    id: "raven-rank-\(role)-\(model)", agentName: role, modelName: model,
                    cliFilter: cliFilter, providerName: providerName, runs: runs, totalTokens: totalTok,
                    successRate: okRate, avgDurationSeconds: avgSec, costUSD: cost,
                    detailSummary: DashboardL10n.format(
                        "dashboard.ranking.total_detail_format", "%@ (%@) · Total %@ tok · %lld runs",
                        providerName, model, DashboardTokenFormatter.compact(totalTok), runs
                    ),
                    recentIssue: nil
                )
            )
        }
    }

    private static func appendCopilotSessionRankingRows(
        _ rows: inout [AgentRankingRow], copilotURL: URL, safeDate: String, timeZone: TimeZone
    ) {
        guard let db = openReadOnlySQLite(path: copilotURL.path) else { return }
        defer { sqlite3_close(db) }
        let offset = sqliteTimeZoneModifier(for: safeDate, timeZone: timeZone)
        let localCreatedAt = "date(e.created_at, '\(offset)')"
        let sql = """
        SELECT
            CASE WHEN s.summary LIKE 'Load /team-lead%' THEN 'M1 · Steering (TL)'
                 WHEN s.summary LIKE '%Task Writer%' OR s.summary LIKE '%Leaf Writer%' THEN 'M1 · Writer'
                 WHEN s.summary LIKE '%Reviewer brief%' THEN 'M1 · Reviewer'
                 WHEN s.summary LIKE '%PR Monitor%' OR e.model LIKE '%flash%' THEN 'M1 · PR Monitor'
                 ELSE 'M2 · Terminal CLI' END as role_group,
            COALESCE(NULLIF(e.copilot_usage_model, ''), NULLIF(e.model, ''), 'default') as effective_model,
            COUNT(*) as runs,
            SUM(MAX(0, COALESCE(e.input_tokens,0)-COALESCE(e.cache_read_tokens,0)-COALESCE(e.cache_write_tokens,0))
                + COALESCE(e.output_tokens,0) + COALESCE(e.cache_read_tokens,0) + COALESCE(e.cache_write_tokens,0)) as total_tok,
            AVG(COALESCE(e.duration_ms, 8500)) / 1000.0,
            1.0 * SUM(CASE WHEN COALESCE(e.finish_reason, '') != 'error' THEN 1 ELSE 0 END) / COUNT(*),
            COUNT(DISTINCT e.session_id || '-' || COALESCE(e.turn_index, 0)) as turns
        FROM assistant_usage_events e
        LEFT JOIN sessions s ON e.session_id = s.id
        WHERE \(localCreatedAt) = '\(safeDate)'
          AND COALESCE(NULLIF(e.copilot_usage_model, ''), NULLIF(e.model, ''), '') NOT LIKE 'group/%'
        GROUP BY role_group, effective_model
        HAVING total_tok > 0
        ORDER BY runs DESC LIMIT 8;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            let role = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? "M2 · Terminal CLI"
            let model = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? "default"
            let runs = Int(max(sqlite3_column_int64(stmt, 2), 0))
            let totalTok = UInt64(max(sqlite3_column_int64(stmt, 3), 0))
            let avgSec = max(sqlite3_column_double(stmt, 4), 0.5)
            let okRate = min(max(sqlite3_column_double(stmt, 5), 0), 1)
            let turns = Int(max(sqlite3_column_int64(stmt, 6), 1))
            guard runs > 0 else { continue }
            let provider = DashboardCLIFilter.copilot.rawValue
            rows.append(
                AgentRankingRow(
                    id: "copilot-session-\(role)-\(model)", agentName: role, modelName: model,
                    cliFilter: .copilot, providerName: provider, runs: runs, totalTokens: totalTok,
                    successRate: okRate, avgDurationSeconds: avgSec, costUSD: 0,
                    detailSummary: "\(role) · \(model) (\(provider)) · \(turns) turns / \(runs) API calls · \(DashboardTokenFormatter.compact(totalTok)) tok",
                    recentIssue: nil
                )
            )
        }
    }

    static func appendCindyRankingRows(
        _ rows: inout [AgentRankingRow], cindyDirURL: URL, safeDate: String
    ) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: cindyDirURL, includingPropertiesForKeys: nil),
              let dbURL = files.first(where: { $0.lastPathComponent.hasPrefix("cindy-") && $0.pathExtension == "db" }),
              let db = openReadOnlySQLite(path: dbURL.path) else { return }
        defer { sqlite3_close(db) }
        let sql = """
        SELECT
            CASE WHEN s.source = 'bot' THEN 'M2 · Cindy Bot (' || COALESCE(NULLIF(s.title, ''), 'Bot') || ')'
                 ELSE 'M2 · Cindy Desktop' END as role_label,
            COALESCE(NULLIF(s.model, ''), 'default') as model_name,
            COALESCE(NULLIF(s.agent_kind, ''), 'pi') as agent_kind,
            SUM(COALESCE(u.tokens, 0)) as total_tok,
            SUM(MAX(COALESCE((SELECT COUNT(*) FROM messages m WHERE m.session_id = s.id AND m.role = 'assistant'), 1), 1)) as calls
        FROM daily_session_usage u
        JOIN sessions s ON u.session_id = s.id
        WHERE u.day = '\(safeDate)'
        GROUP BY role_label, model_name, agent_kind
        HAVING total_tok > 0;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            let role = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? "M2 · Cindy"
            let rawModel = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? "default"
            let model = rawModel.split(separator: "#").first.map(String.init) ?? rawModel
            let kind = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? "pi"
            let totalTok = UInt64(max(sqlite3_column_int64(stmt, 3), 0))
            let calls = Int(max(sqlite3_column_int64(stmt, 4), 1))
            let cli: DashboardCLIFilter = kind.contains("codex") ? .codex : (kind.contains("claude") || kind == "cc" ? .claude : .copilot)
            rows.append(
                AgentRankingRow(
                    id: "cindy-\(role)-\(model)", agentName: role, modelName: model,
                    cliFilter: cli, providerName: cli.rawValue, runs: calls, totalTokens: totalTok,
                    successRate: 1.0, avgDurationSeconds: 6.5, costUSD: 0,
                    detailSummary: "\(role) · \(model) · \(calls) turns · \(DashboardTokenFormatter.compact(totalTok)) tok",
                    recentIssue: nil
                )
            )
        }
    }

    private static func appendFallbackChannelRows(
        _ rows: inout [AgentRankingRow], fallbackEntries: [CLICostQuotaEntry]
    ) {
        for entry in fallbackEntries where entry.interactionCount > 0 && entry.totalTokens > 0 {
            let existingTok = rows.filter { $0.cliFilter == entry.cliFilter }.reduce(UInt64(0)) { $0 + $1.totalTokens }
            guard existingTok == 0 else { continue }
            let roleLabel = entry.cliFilter == .kimi ? "M1 · Reviewer / Research" : (entry.cliFilter == .claude ? "M1 · Steering (Claude)" : "M2 · Dispatcher (CLI)")
            rows.append(
                AgentRankingRow(
                    id: "direct-rank-\(entry.id)", agentName: roleLabel, modelName: entry.modelTag,
                    cliFilter: entry.cliFilter, providerName: entry.displayName,
                    runs: Int(entry.interactionCount), totalTokens: entry.totalTokens,
                    successRate: entry.health == .critical ? 0.94 : 0.99, avgDurationSeconds: 8.4, costUSD: entry.todayCostUSD,
                    detailSummary: DashboardL10n.format(
                        "dashboard.ranking.total_detail_format", "%@ (%@) · Total %@ tok · %lld runs",
                        entry.displayName, entry.modelTag, DashboardTokenFormatter.compact(entry.totalTokens), Int(entry.interactionCount)
                    ),
                    recentIssue: nil
                )
            )
        }
    }

    public typealias SkillsRoiSnapshot = SkillsRoiReport

    public struct LiveEfficiencySummary: Sendable, Equatable {
        public var r1ReviewFailRate: Double = 0
        public var reviewedTasksCount: Int = 0
        public var round3PlusCount: Int = 0
        public var p90TTFTSeconds: Double = 0
        public var cacheHitRate: Double = 0
        public var steeringTokenShare: Double = 0
        public var skillsROI: SkillsRoiSnapshot?
        public var agentEfficiency: AgentEfficiencyWorkbenchSnapshot?
        public var workStatus: WorkStatusWorkbenchSnapshot?
        public var capabilityRadar: CapabilityRadarSnapshot?
    }

    @MainActor
    public static func loadLiveEfficiencySummary(homeURL: URL? = nil) -> LiveEfficiencySummary? {
        guard isLiveEnvironment || homeURL != nil else { return nil }
        let home = homeURL ?? LiveMenuBarSystemStatusProvider.realUserHomeDirectoryURL()
        let whURL = home.appendingPathComponent("Development/AIDash/aidata/L3_merge/warehouse.db")
        let magpieURL = home.appendingPathComponent(".config/magpie/usage.jsonl")
        let skillsURL = home.appendingPathComponent("Library/Application Support/AIDash/jobs/aidata-digest/skills-roi.json")
        let agentEffURL = home.appendingPathComponent("Library/Application Support/AIDash/jobs/aidata-digest/agent-efficiency.json")
        let workStatusURL = home.appendingPathComponent("Library/Application Support/AIDash/jobs/aidata-digest/work-status.json")
        let capabilityRadarURL = home.appendingPathComponent(".local/state/workflow-hub/capability-radar.json")
        let iCloudJobs = iCloudSyncRootURL(homeURL: home).appendingPathComponent("jobs/aidata-digest", isDirectory: true)
        let iCloudSkillsURL = iCloudJobs.appendingPathComponent("skills-roi.json")
        let iCloudAgentEffURL = iCloudJobs.appendingPathComponent("agent-efficiency.json")
        let iCloudWorkStatusURL = iCloudJobs.appendingPathComponent("work-status.json")
        let cacheKey = [
            fileCacheSignature(for: whURL),
            fileCacheSignature(for: magpieURL),
            fileCacheSignature(for: skillsURL),
            fileCacheSignature(for: agentEffURL),
            fileCacheSignature(for: workStatusURL),
            fileCacheSignature(for: capabilityRadarURL),
            fileCacheSignature(for: iCloudSkillsURL),
            fileCacheSignature(for: iCloudAgentEffURL),
            fileCacheSignature(for: iCloudWorkStatusURL),
        ].joined(separator: "|")
        if DashboardTelemetryMainActorCache.cachedLiveEfficiencyKey == cacheKey,
           let cached = DashboardTelemetryMainActorCache.cachedLiveEfficiencySummary {
            return cached
        }
        var summary = LiveEfficiencySummary()
        summary.agentEfficiency = loadAgentEfficiencySnapshot(homeURL: home)
        summary.workStatus = loadWorkStatusSnapshot(homeURL: home)
        populateMagpieEfficiencySummary(&summary, magpieURL: magpieURL)
        populateWarehouseReviewSummary(&summary, whURL: whURL)
        summary.skillsROI = loadSkillsRoiSnapshot(homeURL: home)
        let directRadar = loadCapabilityRadarSnapshot(homeURL: home)
        summary.capabilityRadar = resolvePreferredCapabilityRadar([
            summary.workStatus?.capabilityRadar,
            summary.skillsROI?.capabilityRadar,
            directRadar,
        ])
        DashboardTelemetryMainActorCache.cachedLiveEfficiencyKey = cacheKey
        DashboardTelemetryMainActorCache.cachedLiveEfficiencySummary = summary
        return summary
    }

    nonisolated public static func resolvePreferredCapabilityRadar(
        _ candidates: [CapabilityRadarSnapshot?]
    ) -> CapabilityRadarSnapshot? {
        let compact = candidates.compactMap { $0 }
        guard !compact.isEmpty else { return nil }
        func pickFreshest(withStatus targetStatus: String) -> CapabilityRadarSnapshot? {
            let matching = compact.filter { $0.status == targetStatus }
            guard var best = matching.first else { return nil }
            var bestDate = parseISO8601Date(best.generatedAt ?? best.asOf ?? "")
            for candidate in matching.dropFirst() {
                guard let candidateDate = parseISO8601Date(candidate.generatedAt ?? candidate.asOf ?? "") else {
                    continue
                }
                if let currentBestDate = bestDate {
                    if candidateDate > currentBestDate {
                        best = candidate
                        bestDate = candidateDate
                    }
                } else {
                    best = candidate
                    bestDate = candidateDate
                }
            }
            return best
        }
        return pickFreshest(withStatus: "observed")
            ?? pickFreshest(withStatus: "stale")
            ?? compact.first
    }

    @MainActor
    public static func loadCapabilityRadarSnapshot(homeURL: URL) -> CapabilityRadarSnapshot? {
        let url = homeURL.appendingPathComponent(".local/state/workflow-hub/capability-radar.json")
        guard !isCloudDocsPath(url),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return (try? JSONDecoder().decode(CapabilityRadarSnapshot.self, from: data))
            ?? .unavailable(reason: "invalid_schema")
    }

    @MainActor
    public static func loadWorkStatusSnapshot(homeURL: URL) -> WorkStatusWorkbenchSnapshot? {
        let url = homeURL.appendingPathComponent("Library/Application Support/AIDash/jobs/aidata-digest/work-status.json")
        let iCloudURL = iCloudSyncRootURL(homeURL: homeURL).appendingPathComponent("jobs/aidata-digest/work-status.json")
        if let selected = selectFresherArtifactData(localURL: url, iCloudURL: iCloudURL),
           let decoded = try? JSONDecoder().decode(WorkStatusWorkbenchSnapshot.self, from: selected.data) {
            return decoded
        }
        let whURL = homeURL.appendingPathComponent("Development/AIDash/aidata/L3_merge/warehouse.db")
        if let db = openReadOnlySQLite(path: whURL.path) {
            defer { sqlite3_close(db) }
            return queryFallbackWorkStatus(db: db)
        }
        if selectFresherArtifactData(localURL: url, iCloudURL: iCloudURL) != nil {
            return WorkStatusWorkbenchSnapshot(
                sampleSize: 0,
                coverageStatus: "error",
                errors: ["work-status.json decode failed"]
            )
        }
        return nil
    }

    @MainActor
    public static func loadAgentEfficiencySnapshot(homeURL: URL) -> AgentEfficiencyWorkbenchSnapshot? {
        let url = homeURL.appendingPathComponent("Library/Application Support/AIDash/jobs/aidata-digest/agent-efficiency.json")
        let iCloudURL = iCloudSyncRootURL(homeURL: homeURL).appendingPathComponent("jobs/aidata-digest/agent-efficiency.json")
        guard let data = selectFresherArtifactData(localURL: url, iCloudURL: iCloudURL)?.data else { return nil }
        return try? JSONDecoder().decode(AgentEfficiencyWorkbenchSnapshot.self, from: data)
    }

    @MainActor
    public static func loadSkillsRoiSnapshot(homeURL: URL) -> SkillsRoiSnapshot? {
        let url = homeURL.appendingPathComponent("Library/Application Support/AIDash/jobs/aidata-digest/skills-roi.json")
        let iCloudURL = iCloudSyncRootURL(homeURL: homeURL).appendingPathComponent("jobs/aidata-digest/skills-roi.json")
        guard let data = selectFresherArtifactData(localURL: url, iCloudURL: iCloudURL)?.data else { return nil }
        return try? JSONDecoder().decode(SkillsRoiReport.self, from: data)
    }

    public static func managedSkillDetails(in report: SkillsRoiReport) -> [SkillInspectorDetail] {
        report.skillDetails.filter { !$0.isGhost && !SkillsPseudoSkillGuard.isPseudoSkill($0.skill) }
    }

    private static let allowedSkillPreviewExtensions: Set<String> = [
        "md", "json", "yaml", "yml", "py", "sh", "ts"
    ]
    private static let maxSkillPreviewBytes = 65_536

    public static func loadSkillDocumentPreview(
        skillDir: String,
        relativePath: String,
        skillSlug: String? = nil,
        embeddedPreview: String? = nil,
        homeURL: URL? = nil
    ) -> String? {
        guard isLiveEnvironment || homeURL != nil else { return nil }
        let trimmedSkillDir = skillDir.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRelative = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSkillDir.isEmpty, !trimmedRelative.isEmpty,
              !trimmedRelative.hasPrefix("/"), !trimmedRelative.contains("\\") else {
            return nil
        }
        let relSegments = trimmedRelative.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !relSegments.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
            return nil
        }

        let resolvedHome = (homeURL ?? LiveMenuBarSystemStatusProvider.realUserHomeDirectoryURL())
            .standardizedFileURL
            .resolvingSymlinksInPath()

        let baseSkillURL: URL
        if trimmedSkillDir == "~" {
            baseSkillURL = resolvedHome
        } else if trimmedSkillDir.hasPrefix("~/") {
            baseSkillURL = resolvedHome.appendingPathComponent(String(trimmedSkillDir.dropFirst(2)), isDirectory: true)
        } else if trimmedSkillDir.hasPrefix("/") {
            baseSkillURL = URL(fileURLWithPath: trimmedSkillDir, isDirectory: true)
        } else {
            return nil
        }

        let trimmedSlug = skillSlug?.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = (trimmedSlug?.isEmpty == false ? trimmedSlug : nil) ?? baseSkillURL.lastPathComponent
        guard !slug.isEmpty, !slug.contains("/"), !slug.contains("\\"), slug != ".", slug != ".." else {
            return nil
        }
        let repoCandidates = (try? FileManager.default.contentsOfDirectory(
            at: resolvedHome.appendingPathComponent("Development", isDirectory: true),
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ))?.filter { url in
            (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        }.flatMap { repo in
            [
                repo.appendingPathComponent(".agents/skills/\(slug)/\(trimmedRelative)"),
                repo.appendingPathComponent(".claude/skills/\(slug)/\(trimmedRelative)"),
            ]
        } ?? []
        let candidates = [
            resolvedHome.appendingPathComponent(".agents/skills/\(slug)/\(trimmedRelative)"),
            resolvedHome.appendingPathComponent(".claude/skills/\(slug)/\(trimmedRelative)"),
            baseSkillURL.appendingPathComponent(trimmedRelative, isDirectory: false),
            resolvedHome.appendingPathComponent("Development/user-skills/skills/\(slug)/\(trimmedRelative)"),
        ] + repoCandidates + [
            iCloudSyncRootURL(homeURL: resolvedHome).appendingPathComponent("skills-mirror/\(slug)/\(trimmedRelative)"),
        ]
        for candidate in candidates {
            if let content = readSkillDocumentPreview(candidate, resolvedHome: resolvedHome) {
                return content
            }
        }
        let embedded = embeddedPreview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return embedded.isEmpty ? nil : embedded
    }

    private static func readSkillDocumentPreview(_ candidateURL: URL, resolvedHome: URL) -> String? {
        guard !isCloudDocsPath(candidateURL) else { return nil }
        let candidate = candidateURL.standardizedFileURL.resolvingSymlinksInPath()
        guard !isCloudDocsPath(candidate) else { return nil }
        let ext = candidate.pathExtension.lowercased()
        guard allowedSkillPreviewExtensions.contains(ext),
              isAllowedSkillDocumentURL(candidate, resolvedHome: resolvedHome) else { return nil }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: candidate.path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let handle = try? FileHandle(forReadingFrom: candidate) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxSkillPreviewBytes) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func isAllowedSkillDocumentURL(_ candidateURL: URL, resolvedHome: URL) -> Bool {
        guard !isCloudDocsPath(candidateURL) else { return false }
        let candidatePath = candidateURL.path
        let directRoots = [
            resolvedHome.appendingPathComponent("Development/user-skills/skills", isDirectory: true),
            resolvedHome.appendingPathComponent(".agents/skills", isDirectory: true),
            resolvedHome.appendingPathComponent(".claude/skills", isDirectory: true),
            iCloudSyncRootURL(homeURL: resolvedHome).appendingPathComponent("skills-mirror", isDirectory: true)
        ]
        for root in directRoots {
            let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path
            if candidatePath.hasPrefix(rootPath.hasSuffix("/") ? rootPath : rootPath + "/") {
                return true
            }
        }

        let devRoot = resolvedHome.appendingPathComponent("Development", isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
            .path
        let devPrefix = devRoot.hasSuffix("/") ? devRoot : devRoot + "/"
        guard candidatePath.hasPrefix(devPrefix) else { return false }
        let remainder = String(candidatePath.dropFirst(devPrefix.count))
        let parts = remainder.split(separator: "/").map(String.init)
        guard parts.count >= 3 else { return false }
        let repoName = parts[0]
        guard !repoName.isEmpty, repoName != ".", repoName != "..", repoName != "worktrees", repoName != "handoff" else {
            return false
        }
        if (parts[1] == ".agents" || parts[1] == ".claude") && parts[2] == "skills" && parts.count >= 5 {
            return true
        }
        if parts[1] == "skills" && parts.count >= 4 {
            return true
        }
        return false
    }

    private static func populateWarehouseReviewSummary(_ summary: inout LiveEfficiencySummary, whURL: URL) {
        guard let db = openReadOnlySQLite(path: whURL.path) else { return }
        defer { sqlite3_close(db) }
        let sql = """
        SELECT COUNT(*), SUM(CASE WHEN r1_fail > 0 OR max_round >= 2 THEN 1 ELSE 0 END), SUM(CASE WHEN max_round >= 3 THEN 1 ELSE 0 END)
        FROM (SELECT goal_id, task_id, MAX(round_no) as max_round, SUM(CASE WHEN round_no = 1 AND v5_verdict = 'FAIL' THEN 1 ELSE 0 END) as r1_fail
              FROM fact_gtt_task_run WHERE role_name IN ('reviewer', 'code_reviewer', 'planner_reviewer') GROUP BY goal_id, task_id);
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
            defer { sqlite3_finalize(stmt) }
            if sqlite3_step(stmt) == SQLITE_ROW {
                let total = Int(max(sqlite3_column_int64(stmt, 0), 0))
                let failed = Int(max(sqlite3_column_int64(stmt, 1), 0))
                summary.reviewedTasksCount = total
                summary.round3PlusCount = Int(max(sqlite3_column_int64(stmt, 2), 0))
                if total > 0 { summary.r1ReviewFailRate = Double(failed) / Double(total) }
            }
        }
        if summary.agentEfficiency == nil {
            summary.agentEfficiency = buildFallbackAgentEfficiency(db: db, summary: summary)
        } else if let current = summary.agentEfficiency, current.agentRetro == nil,
                  let fallbackRetro = queryFallbackAgentRetro(db: db) {
            summary.agentEfficiency = AgentEfficiencyWorkbenchSnapshot(
                schemaVersion: current.schemaVersion,
                windowCST: current.windowCST,
                windowStart: current.windowStart,
                windowEnd: current.windowEnd,
                sourceAsOf: current.sourceAsOf,
                sampleSize: current.sampleSize,
                coverageStatus: current.coverageStatus,
                roles: current.roles,
                roundSummary: current.roundSummary,
                dailySeries: current.dailySeries,
                agentRetro: fallbackRetro
            )
        }
        if summary.workStatus == nil {
            summary.workStatus = queryFallbackWorkStatus(db: db)
        }
    }

    private struct FallbackWorkStreamRow {
        let sessionUID: String
        let source: String
        let sessionIDShort: String
        let goalID: String
        let isUnassigned: Bool
        let goalTitle: String
        let repoName: String?
        let branchName: String?
        let goalStatus: String
        let reviewBadge: String?
        let roleKey: String
        let modelID: String?
        let summaryLabel: String?
        let startedAt: String?
        let endedAt: String?
        let durationSec: Double
        let turnCount: Int
        let totalTokens: UInt64
        let skillsJSON: String
        let searchReadCalls: Int
        let codeEditCalls: Int
        let verifyScriptCalls: Int
        let spinReworkCalls: Int
        let filesChangedCount: Int
        let commitsCount: Int
        let prNumber: Int?
        let refSkillsCSV: String?
        let scriptSkillsCSV: String?
        let cstDay: String?
        let windowStart: String?
        let windowEnd: String?
    }

    private static func parseFallbackSkillList(_ jsonRaw: String) -> [String] {
        guard let data = jsonRaw.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        return arr.compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty && !SkillsPseudoSkillGuard.isPseudoSkill($0) }
    }

    private static func parseFallbackSkillCSV(_ csvRaw: String?) -> Set<String> {
        guard let csvRaw, !csvRaw.isEmpty else { return [] }
        return Set(
            csvRaw.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty && !SkillsPseudoSkillGuard.isPseudoSkill($0) }
        )
    }

    private static func buildFallbackGoalSignals(
        isUnassigned: Bool,
        reviewBadge: String?,
        split: WorkStatusActionSplit,
        skills: [WorkStatusGoalSkillTouch],
        filesChanged: Int,
        prNumber: Int?
    ) -> [WorkStatusAISignal] {
        var out: [WorkStatusAISignal] = []
        let emptySkills = skills.filter(\.emptyLoad).map(\.skill)
        if !emptySkills.isEmpty {
            let joinedZh = emptySkills.prefix(3).joined(separator: "、")
            let joinedEn = emptySkills.prefix(3).joined(separator: ", ")
            out.append(WorkStatusAISignal(
                kind: "empty_skill_load",
                severity: "warning",
                target: "skill_owner",
                labelZh: "技能空载提醒：\(joinedZh) 已加载但未命中参考文档或脚本",
                labelEn: "Unused skill context: \(joinedEn) loaded without script or reference use"
            ))
        }
        if split.codeEditCalls > 0 && Double(split.searchReadCalls) / Double(max(1, split.codeEditCalls)) >= 4.0 && split.searchReadCalls >= 8 {
            let ratio = String(format: "%.1f", Double(split.searchReadCalls) / Double(max(1, split.codeEditCalls)))
            out.append(WorkStatusAISignal(
                kind: "high_search_to_edit",
                severity: "info",
                target: "context_routing",
                labelZh: "探查阅读占比偏高（探查与编辑比 \(ratio)x），可补充上下文目录索引",
                labelEn: "High read-to-edit ratio (\(ratio)x); consider tightening context routing"
            ))
        }
        if split.spinReworkCalls > 0 {
            out.append(WorkStatusAISignal(
                kind: "script_or_rework_friction",
                severity: "warning",
                target: "tooling",
                labelZh: "验证或脚本重试 \(split.spinReworkCalls) 次，建议收紧前置参数校验与单步验证",
                labelEn: "Observed \(split.spinReworkCalls) verification retries; tighten preflight validation"
            ))
        }
        if reviewBadge == "R3+" {
            out.append(WorkStatusAISignal(
                kind: "multi_round_review",
                severity: "warning",
                target: "spec_alignment",
                labelZh: "多轮审查返工才收敛，建议前置对齐验收边界",
                labelEn: "Converged after three or more review rounds; tighten upfront acceptance criteria"
            ))
        } else if reviewBadge == "R1" && (prNumber != nil || filesChanged > 0) && split.spinReworkCalls == 0 {
            out.append(WorkStatusAISignal(
                kind: "first_pass_clean",
                severity: "positive",
                target: "workflow",
                labelZh: "首轮审查一次通过，探查与编码节奏均衡",
                labelEn: "Clean first-pass delivery with balanced read-edit-verify flow"
            ))
        }
        if out.isEmpty && !isUnassigned && filesChanged > 0 {
            out.append(WorkStatusAISignal(
                kind: "steady_delivery",
                severity: "positive",
                target: "workflow",
                labelZh: "交付链路平稳，无空载技能或脚本阻塞",
                labelEn: "Steady delivery with no empty skill loads or script blockers"
            ))
        }
        return Array(out.prefix(5))
    }

    // swiftlint:disable:next function_body_length
    private static func queryFallbackWorkStatus(db: OpaquePointer) -> WorkStatusWorkbenchSnapshot? {
        guard let hasTable = sqliteTableExists(db, name: "fact_session_work_summary") else {
            return WorkStatusWorkbenchSnapshot(sampleSize: 0, coverageStatus: "error")
        }
        guard hasTable else {
            return WorkStatusWorkbenchSnapshot(sampleSize: 0, coverageStatus: "missing")
        }
        let hasDimGoal = sqliteTableExists(db, name: "dim_goal") == true
        let hasTaskRun = sqliteTableExists(db, name: "fact_gtt_task_run") == true
        let hasRefHits = sqliteTableExists(db, name: "reference_hits") == true
        let hasScriptCall = sqliteTableExists(db, name: "script_call") == true
        let goalCTE = hasDimGoal
            ? """
            SELECT g.goal_id, g.title, COALESCE(NULLIF(g.derived_actual_status, ''), NULLIF(g.static_header_status, ''), 'active') AS goal_status,
                   ROW_NUMBER() OVER (PARTITION BY g.goal_id ORDER BY COALESCE(g.last_event_at, '') DESC, g.goal_uid DESC) AS rn
            FROM dim_goal AS g
            """
            : "SELECT '' AS goal_id, '' AS title, 'active' AS goal_status, 1 AS rn WHERE 0"
        let roundCTE = hasTaskRun
            ? """
            SELECT tr.goal_id,
                   MAX(CASE WHEN tr.round_no IS NULL OR tr.round_no < 1 OR tr.round_no = 10 THEN 1 ELSE tr.round_no END) AS max_round,
                   MAX(CASE WHEN (tr.round_no IS NULL OR tr.round_no IN (1, 10)) AND (UPPER(COALESCE(tr.v5_verdict, '')) = 'FAIL' OR LOWER(COALESCE(tr.status, '')) = 'failed') THEN 1 ELSE 0 END) AS had_r1_fail
            FROM fact_gtt_task_run AS tr WHERE tr.goal_id IS NOT NULL AND tr.goal_id != '' GROUP BY tr.goal_id
            """
            : "SELECT '' AS goal_id, 1 AS max_round, 0 AS had_r1_fail WHERE 0"
        let refCTE = hasRefHits
            ? """
            SELECT LOWER(SUBSTR(r.session_id, 1, 8)) AS sid, COUNT(DISTINCT r.hit_uid) AS cnt, GROUP_CONCAT(DISTINCT r.skill) AS csv
            FROM reference_hits AS r CROSS JOIN bounds AS b
            WHERE r.session_id IS NOT NULL AND LENGTH(r.session_id) >= 8 AND (r.cst_day IS NULL OR r.cst_day BETWEEN b.start_day AND b.end_day)
            GROUP BY LOWER(SUBSTR(r.session_id, 1, 8))
            """
            : "SELECT '' AS sid, 0 AS cnt, NULL AS csv WHERE 0"
        let scrCTE = hasScriptCall
            ? """
            SELECT LOWER(SUBSTR(sc.session_id, 1, 8)) AS sid, COUNT(DISTINCT sc.call_uid) AS cnt,
                   SUM(CASE WHEN sc.exit_code IS NOT NULL AND sc.exit_code != 0 THEN 1 ELSE 0 END) AS fail_cnt, GROUP_CONCAT(DISTINCT sc.skill) AS csv
            FROM script_call AS sc CROSS JOIN bounds AS b
            WHERE sc.session_id IS NOT NULL AND LENGTH(sc.session_id) >= 8 AND (sc.cst_day IS NULL OR sc.cst_day BETWEEN b.start_day AND b.end_day)
            GROUP BY LOWER(SUBSTR(sc.session_id, 1, 8))
            """
            : "SELECT '' AS sid, 0 AS cnt, 0 AS fail_cnt, NULL AS csv WHERE 0"

        let sql = """
        WITH anchor AS (
            SELECT COALESCE((SELECT MAX(s.cst_day) FROM fact_session_work_summary AS s WHERE s.cst_day IS NOT NULL), date('now', '+8 hours')) AS end_day
        ),
        bounds AS (
            SELECT date(a.end_day, '-13 days') AS start_day, a.end_day AS end_day FROM anchor AS a
        ),
        latest_goals AS (\(goalCTE)),
        goal_rounds AS (\(roundCTE)),
        ref_t AS (\(refCTE)),
        scr_t AS (\(scrCTE))
        SELECT
            s.session_uid, COALESCE(s.source, 'copilot_cli'), COALESCE(s.session_id_short, '00000000'),
            COALESCE(NULLIF(s.goal_id, ''), 'unassigned-daily') AS gid,
            CASE WHEN s.goal_id IS NULL OR s.goal_id = '' THEN 1 ELSE 0 END AS unass,
            CASE WHEN s.goal_id IS NULL OR s.goal_id = '' THEN '日常独立会话（未绑定独立 Goal）' ELSE COALESCE(NULLIF(lg.title, ''), s.goal_id) END,
            s.repo_name, s.branch_name,
            CASE WHEN s.goal_id IS NULL OR s.goal_id = '' THEN 'daily' ELSE COALESCE(lg.goal_status, 'active') END,
            CASE WHEN s.goal_id IS NULL OR s.goal_id = '' OR gr.max_round IS NULL THEN NULL
                 WHEN gr.max_round >= 3 THEN 'R3+' WHEN gr.max_round = 2 OR gr.had_r1_fail = 1 THEN 'R2' ELSE 'R1' END,
            COALESCE(s.role_key, 'writer'), s.model_id, s.summary_label, s.started_at, s.ended_at,
            COALESCE(s.duration_sec, 0.0), COALESCE(s.turn_count, 0), COALESCE(s.total_tokens, 0), COALESCE(s.skills_json, '[]'),
            MAX(COALESCE(s.search_read_calls, 0), COALESCE(rt.cnt, 0)),
            COALESCE(s.code_edit_calls, 0),
            MAX(COALESCE(s.verify_script_calls, 0), COALESCE(st.cnt, 0)),
            MAX(COALESCE(s.spin_rework_calls, 0), COALESCE(st.fail_cnt, 0)),
            COALESCE(s.files_changed_count, 0), COALESCE(s.commits_count, 0), s.pr_number,
            rt.csv, st.csv, s.cst_day, b.start_day, b.end_day
        FROM fact_session_work_summary AS s
        CROSS JOIN bounds AS b
        LEFT JOIN latest_goals AS lg ON lg.goal_id = COALESCE(NULLIF(s.goal_id, ''), 'unassigned-daily') AND lg.rn = 1
        LEFT JOIN goal_rounds AS gr ON gr.goal_id = COALESCE(NULLIF(s.goal_id, ''), 'unassigned-daily')
        LEFT JOIN ref_t AS rt ON rt.sid = LOWER(s.session_id_short)
        LEFT JOIN scr_t AS st ON st.sid = LOWER(s.session_id_short)
        WHERE s.cst_day BETWEEN b.start_day AND b.end_day;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return WorkStatusWorkbenchSnapshot(sampleSize: 0, coverageStatus: "error")
        }
        defer { sqlite3_finalize(stmt) }
        var rows: [FallbackWorkStreamRow] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { return WorkStatusWorkbenchSnapshot(sampleSize: 0, coverageStatus: "error") }
            let prCol = sqlite3_column_type(stmt, 25) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(stmt, 25))
            rows.append(FallbackWorkStreamRow(
                sessionUID: sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? "",
                source: sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? "copilot_cli",
                sessionIDShort: String((sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? "00000000").prefix(8)),
                goalID: sqlite3_column_text(stmt, 3).map { String(cString: $0) } ?? "unassigned-daily",
                isUnassigned: sqlite3_column_int64(stmt, 4) != 0,
                goalTitle: sqlite3_column_text(stmt, 5).map { String(cString: $0) } ?? "",
                repoName: sqlite3_column_text(stmt, 6).map { String(cString: $0) },
                branchName: sqlite3_column_text(stmt, 7).map { String(cString: $0) },
                goalStatus: sqlite3_column_text(stmt, 8).map { String(cString: $0) } ?? "active",
                reviewBadge: sqlite3_column_text(stmt, 9).map { String(cString: $0) },
                roleKey: sqlite3_column_text(stmt, 10).map { String(cString: $0) } ?? "writer",
                modelID: sqlite3_column_text(stmt, 11).map { String(cString: $0) },
                summaryLabel: sqlite3_column_text(stmt, 12).map { String(cString: $0) },
                startedAt: sqlite3_column_text(stmt, 13).map { String(cString: $0) },
                endedAt: sqlite3_column_text(stmt, 14).map { String(cString: $0) },
                durationSec: max(0, sqlite3_column_double(stmt, 15)),
                turnCount: max(0, Int(sqlite3_column_int64(stmt, 16))),
                totalTokens: UInt64(max(0, sqlite3_column_int64(stmt, 17))),
                skillsJSON: sqlite3_column_text(stmt, 18).map { String(cString: $0) } ?? "[]",
                searchReadCalls: max(0, Int(sqlite3_column_int64(stmt, 19))),
                codeEditCalls: max(0, Int(sqlite3_column_int64(stmt, 20))),
                verifyScriptCalls: max(0, Int(sqlite3_column_int64(stmt, 21))),
                spinReworkCalls: max(0, Int(sqlite3_column_int64(stmt, 22))),
                filesChangedCount: max(0, Int(sqlite3_column_int64(stmt, 23))),
                commitsCount: max(0, Int(sqlite3_column_int64(stmt, 24))),
                prNumber: prCol.flatMap { $0 > 0 ? $0 : nil },
                refSkillsCSV: sqlite3_column_text(stmt, 26).map { String(cString: $0) },
                scriptSkillsCSV: sqlite3_column_text(stmt, 27).map { String(cString: $0) },
                cstDay: sqlite3_column_text(stmt, 28).map { String(cString: $0) },
                windowStart: sqlite3_column_text(stmt, 29).map { String(cString: $0) },
                windowEnd: sqlite3_column_text(stmt, 30).map { String(cString: $0) }
            ))
        }
        return assembleFallbackWorkStatus(rows: rows)
    }

    private static func resolveFallbackReferenceDate(
        asOfMax: String?,
        windowEnd: String?,
        latestTimestamps: [String]
    ) -> Date? {
        let maxGoalDate = latestTimestamps
            .compactMap { WorkStatusDerivationHelper.parseActivityTimestamp($0, endOfDayCST: false) }
            .max()
        let anchorDate = WorkStatusDerivationHelper.parseActivityTimestamp(
            asOfMax ?? windowEnd,
            endOfDayCST: true
        )
        if let anchorDate, let maxGoalDate {
            return max(anchorDate, maxGoalDate)
        }
        return anchorDate ?? maxGoalDate
    }

    // swiftlint:disable:next function_body_length
    private static func assembleFallbackWorkStatus(rows: [FallbackWorkStreamRow]) -> WorkStatusWorkbenchSnapshot {
        guard !rows.isEmpty else {
            return WorkStatusWorkbenchSnapshot(sampleSize: 0, coverageStatus: "unknown")
        }
        struct GoalAccum {
            var goalID: String
            var title: String
            var isUnassigned: Bool
            var repo: String?
            var status: String
            var reviewBadge: String?
            var latestTS: String = ""
            var durationSec: Double = 0
            var turnCount: Int = 0
            var totalTokens: UInt64 = 0
            var sr: Int = 0, ce: Int = 0, vs: Int = 0, sw: Int = 0
            var files: Int = 0, commits: Int = 0
            var prNumber: Int?
            var skillsTouch: [String: (loads: Int, refs: Int, scripts: Int)] = [:]
            var sessions: [WorkStatusSessionReceipt] = []
        }
        var byGoal: [String: GoalAccum] = [:]
        var asOfMax: String?
        for r in rows {
            if let d = r.cstDay, asOfMax == nil || d > (asOfMax ?? "") { asOfMax = d }
            var g = byGoal[r.goalID] ?? GoalAccum(
                goalID: r.goalID, title: r.goalTitle, isUnassigned: r.isUnassigned,
                repo: r.repoName, status: r.goalStatus, reviewBadge: r.reviewBadge
            )
            if g.repo == nil, let rn = r.repoName, !rn.isEmpty { g.repo = rn }
            g.durationSec += r.durationSec
            g.turnCount = saturatingAddInt(g.turnCount, r.turnCount)
            g.totalTokens = saturatingAddUInt64(g.totalTokens, r.totalTokens)
            g.sr = saturatingAddInt(g.sr, r.searchReadCalls)
            g.ce = saturatingAddInt(g.ce, r.codeEditCalls)
            g.vs = saturatingAddInt(g.vs, r.verifyScriptCalls)
            g.sw = saturatingAddInt(g.sw, r.spinReworkCalls)
            g.files = saturatingAddInt(g.files, r.filesChangedCount)
            g.commits = saturatingAddInt(g.commits, r.commitsCount)
            if let pr = r.prNumber, g.prNumber == nil || pr > (g.prNumber ?? 0) { g.prNumber = pr }
            let ts = r.endedAt ?? r.startedAt ?? ""
            if ts > g.latestTS { g.latestTS = ts }

            let refSet = parseFallbackSkillCSV(r.refSkillsCSV)
            let scrSet = parseFallbackSkillCSV(r.scriptSkillsCSV)
            let allSk = (Set(parseFallbackSkillList(r.skillsJSON)).union(refSet).union(scrSet)).sorted()
            var sessSkills: [WorkStatusSessionSkillTouch] = []
            for sk in allSk {
                let uRef = refSet.contains(sk), uScr = scrSet.contains(sk)
                sessSkills.append(WorkStatusSessionSkillTouch(skill: sk, usedReference: uRef, usedScript: uScr))
                var cur = g.skillsTouch[sk] ?? (0, 0, 0)
                cur.loads += 1
                if uRef { cur.refs += 1 }
                if uScr { cur.scripts += 1 }
                g.skillsTouch[sk] = cur
            }
            let rKey = r.roleKey.lowercased()
            g.sessions.append(WorkStatusSessionReceipt(
                sessionUID: r.sessionUID, sessionIDShort: r.sessionIDShort, source: r.source,
                roleKey: rKey, roleLabelZh: fallbackPlainRoleZh(for: rKey), roleLabelEn: fallbackPlainRoleEn(for: rKey),
                modelID: r.modelID, branch: r.branchName, summaryLabel: r.summaryLabel,
                startedAt: r.startedAt, endedAt: r.endedAt, cstDay: r.cstDay,
                durationSec: r.durationSec, turnCount: r.turnCount, totalTokens: r.totalTokens,
                skillsUsed: sessSkills,
                actionSplit: WorkStatusActionSplit(
                    searchReadCalls: r.searchReadCalls, codeEditCalls: r.codeEditCalls,
                    verifyScriptCalls: r.verifyScriptCalls, spinReworkCalls: r.spinReworkCalls
                ),
                outputs: WorkStatusSessionOutputs(filesChangedCount: r.filesChangedCount, commitsCount: r.commitsCount, prNumber: r.prNumber)
            ))
            byGoal[r.goalID] = g
        }
        let sortedGoals = byGoal.values.sorted {
            if $0.latestTS != $1.latestTS { return $0.latestTS > $1.latestTS }
            return (!$0.isUnassigned ? 1 : 0) > (!$1.isUnassigned ? 1 : 0)
        }
        let referenceDate = resolveFallbackReferenceDate(
            asOfMax: asOfMax,
            windowEnd: rows.first?.windowEnd,
            latestTimestamps: sortedGoals.filter { !$0.isUnassigned }.map(\.latestTS)
        )
        var goalsOut: [WorkStatusGoalRow] = []
        var grandDur = 0.0, grandTok: UInt64 = 0, grandFiles = 0, grandCommits = 0
        var grandSR = 0, grandCE = 0, grandVS = 0, grandSW = 0, activeGoals = 0
        var prsSeen: Set<String> = []
        for g in sortedGoals {
            let sessSorted = g.sessions.sorted { ($0.endedAt ?? $0.startedAt ?? "") > ($1.endedAt ?? $1.startedAt ?? "") }
            let skillsOut = g.skillsTouch.keys.sorted().compactMap { sk -> WorkStatusGoalSkillTouch? in
                guard let st = g.skillsTouch[sk] else { return nil }
                return WorkStatusGoalSkillTouch(skill: sk, sessionLoads: st.loads, referenceSessions: st.refs, scriptSessions: st.scripts)
            }
            let split = WorkStatusActionSplit(searchReadCalls: g.sr, codeEditCalls: g.ce, verifyScriptCalls: g.vs, spinReworkCalls: g.sw)
            let sigs = buildFallbackGoalSignals(
                isUnassigned: g.isUnassigned, reviewBadge: g.reviewBadge, split: split,
                skills: skillsOut, filesChanged: g.files, prNumber: g.prNumber
            )
            let latestActivity = g.latestTS.isEmpty ? nil : g.latestTS
            let derivedFocus = WorkStatusDerivationHelper.deriveFocusBucket(
                isUnassigned: g.isUnassigned,
                status: g.status,
                latestActivityAt: latestActivity,
                referenceDate: referenceDate,
                reviewRoundBadge: g.reviewBadge,
                actionSplit: split,
                aiSignals: sigs,
                skillWatermarks: []
            )
            if !g.isUnassigned { activeGoals += 1 }
            grandDur += g.durationSec
            grandTok = saturatingAddUInt64(grandTok, g.totalTokens)
            grandFiles = saturatingAddInt(grandFiles, g.files)
            grandCommits = saturatingAddInt(grandCommits, g.commits)
            if let pr = g.prNumber { prsSeen.insert("\(g.repo ?? g.goalID)#\(pr)") }
            grandSR = saturatingAddInt(grandSR, g.sr)
            grandCE = saturatingAddInt(grandCE, g.ce)
            grandVS = saturatingAddInt(grandVS, g.vs)
            grandSW = saturatingAddInt(grandSW, g.sw)
            goalsOut.append(WorkStatusGoalRow(
                goalID: g.goalID, title: g.title, isUnassignedBucket: g.isUnassigned, repo: g.repo,
                status: g.status, reviewRoundBadge: g.reviewBadge, latestActivityAt: latestActivity,
                durationSec: (g.durationSec * 10).rounded() / 10, turnCount: g.turnCount, totalTokens: g.totalTokens,
                skillsUsed: skillsOut, focusBucket: derivedFocus.bucket, isFocusAnomaly: derivedFocus.isAnomaly,
                actionSplit: split,
                outputs: WorkStatusGoalOutputs(filesChangedCount: g.files, commitsCount: g.commits, prNumber: g.prNumber, sessionCount: sessSorted.count),
                aiSignals: sigs, sessions: sessSorted
            ))
        }
        let cov = (grandTok == 0 && (grandSR + grandCE + grandVS + grandSW) == 0) ? "partial" : "healthy"
        let pulse = WorkStatusPulseSummary(
            goalsCount: activeGoals, bucketsCount: goalsOut.count, sessionsCount: rows.count,
            durationSec: (grandDur * 10).rounded() / 10, totalTokens: grandTok,
            filesChangedCount: grandFiles, commitsCount: grandCommits, prsTouchedCount: prsSeen.count,
            actionSplit: WorkStatusActionSplit(searchReadCalls: grandSR, codeEditCalls: grandCE, verifyScriptCalls: grandVS, spinReworkCalls: grandSW)
        )
        return WorkStatusWorkbenchSnapshot(
            windowCST: "14d", windowStart: rows.first?.windowStart, windowEnd: rows.first?.windowEnd,
            sourceAsOf: asOfMax, sampleSize: rows.count, coverageStatus: cov, pulse: pulse, goals: goalsOut
        )
    }

    private static func fallbackPlainRoleZh(for key: String) -> String {
        switch key {
        case "m3": return "总控协调"
        case "m2": return "话题编排"
        case "m1": return "主控编排"
        case "designer": return "视觉设计"
        case "writer": return "编码实现"
        case "reviewer": return "独立审查"
        case "explorer": return "代码探查"
        case "pr_monitor": return "交付监控"
        default: return key
        }
    }

    private static func fallbackPlainRoleEn(for key: String) -> String {
        switch key {
        case "m3": return "Top-Level Coordinator"
        case "m2": return "Topic Dispatcher"
        case "m1": return "Goal Lead"
        case "designer": return "Visual Designer"
        case "writer": return "Code Implementation"
        case "reviewer": return "Independent Reviewer"
        case "explorer": return "Code Explorer"
        case "pr_monitor": return "Delivery Monitor"
        default: return key
        }
    }

    private static func buildFallbackAgentEfficiency(
        db: OpaquePointer,
        summary: LiveEfficiencySummary
    ) -> AgentEfficiencyWorkbenchSnapshot? {
        let byRole = queryFallbackRoleRows(db: db)
        let dailyPoints = queryFallbackDailyPoints(db: db)
        let fallbackRetro = queryFallbackAgentRetro(db: db)
        guard !byRole.isEmpty || !dailyPoints.isEmpty || (fallbackRetro?.sampleSize ?? 0) > 0 else { return nil }
        let orderedKeys = ["m3", "m2", "m1", "designer", "writer", "reviewer", "explorer", "pr_monitor"]
        let roles = orderedKeys.map { key in
            byRole[key] ?? AgentRoleEfficiencyRow(
                roleKey: key,
                roleLabel: defaultRoleLabelZh(for: key),
                roleLabelEn: defaultRoleLabelEn(for: key)
            )
        }
        let execRoles = roles.filter { ["writer", "reviewer", "designer"].contains($0.roleKey) }
        let r1Sum = execRoles.reduce(0) { saturatingAddInt($0, $1.r1Count) }
        let r2Sum = execRoles.reduce(0) { saturatingAddInt($0, $1.r2Count) }
        let r3Sum = execRoles.reduce(0) { saturatingAddInt($0, $1.r3PlusCount) }
        let evalTotal = saturatingAddInt(saturatingAddInt(r1Sum, r2Sum), r3Sum)
        let fallbackPass = summary.reviewedTasksCount > 0 ? max(0, 1.0 - summary.r1ReviewFailRate) : nil
        let roundSummary = AgentRoundDistributionSummary(
            r1Count: r1Sum,
            r2Count: r2Sum,
            r3PlusCount: r3Sum,
            evaluatedTasks: evalTotal,
            r1PassRate: evalTotal > 0 ? Double(r1Sum) / Double(evalTotal) : fallbackPass,
            steeringTokenShare: summary.steeringTokenShare > 0 ? summary.steeringTokenShare : nil,
            ttftP90Sec: summary.p90TTFTSeconds > 0 ? summary.p90TTFTSeconds : nil,
            cacheHitRate: summary.cacheHitRate > 0 ? summary.cacheHitRate : nil
        )
        let sampleSize = max(
            roles.reduce(0) { saturatingAddInt($0, $1.runsCount) },
            max(dailyPoints.reduce(0) { saturatingAddInt($0, $1.tasksCompleted) }, fallbackRetro?.sampleSize ?? 0)
        )
        return AgentEfficiencyWorkbenchSnapshot(
            schemaVersion: 1,
            windowCST: "14d",
            windowStart: dailyPoints.first?.day,
            windowEnd: dailyPoints.last?.day,
            sourceAsOf: dailyPoints.last?.day ?? fallbackRetro?.sourceAsOf,
            sampleSize: sampleSize,
            coverageStatus: sampleSize > 0 ? "partial" : "unknown",
            roles: roles,
            roundSummary: roundSummary,
            dailySeries: dailyPoints,
            agentRetro: fallbackRetro
        )
    }

    private static let fallbackRetroLayerMeta: [(key: String, zh: String, en: String)] = [
        ("role", "角色边界", "Role Boundaries"),
        ("handoff", "交接完整度", "Handoff Completeness"),
        ("invoke", "工具与参考调用", "Tool & Reference Invocation"),
        ("exec", "执行与返工收敛", "Execution & Rework Convergence"),
        ("friction", "人机协作摩擦", "Human-Agent Collaboration Friction"),
        ("horizon", "长程上下文损耗", "Long-Horizon Context Waste"),
    ]

    private static func sqliteTableExists(_ db: OpaquePointer, name: String) -> Bool? {
        let sql = "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?1 LIMIT 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, (name as NSString).utf8String, -1, nil)
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_ROW { return true }
        if rc == SQLITE_DONE { return false }
        return nil
    }

    private struct FallbackLayerStats {
        let pre: Int
        let post: Int
        let sessions: Int
        let role: String?
        let skill: String?
        let ver: String?
        let asOf: String?
    }

    private struct FallbackHorizonRawRow {
        let cat: String
        let rkey: String
        let skill: String
        let turns: Int
        let toks: UInt64
        let dur: Double
    }

    private static func queryFallbackAgentRetro(db: OpaquePointer) -> AgentRetroWorkbenchSummary? {
        let emptyLayers = fallbackRetroLayerMeta.map {
            AgentRetroLayerRow(layerKey: $0.key, labelZh: $0.zh, labelEn: $0.en)
        }
        guard let hasFindings = sqliteTableExists(db, name: "fact_agent_retro_finding"),
              let hasHorizon = sqliteTableExists(db, name: "fact_agent_horizon_waste") else {
            return AgentRetroWorkbenchSummary(coverageStatus: "error", sampleSize: 0, layers: emptyLayers)
        }
        guard hasFindings || hasHorizon else {
            return AgentRetroWorkbenchSummary(coverageStatus: "missing", sampleSize: 0, layers: emptyLayers)
        }

        let findings: ([String: FallbackLayerStats], Int, [AgentRetroSkillWatermark])
        if hasFindings {
            guard let queried = queryFallbackRetroFindings(db: db) else {
                return AgentRetroWorkbenchSummary(coverageStatus: "error", sampleSize: 0, layers: emptyLayers)
            }
            findings = queried
        } else {
            findings = ([:], 0, [])
        }

        let horizon: ([AgentHorizonWasteItem], Int, String?)
        if hasHorizon {
            guard let queried = queryFallbackHorizonWaste(db: db) else {
                return AgentRetroWorkbenchSummary(coverageStatus: "error", sampleSize: 0, layers: emptyLayers)
            }
            horizon = queried
        } else {
            horizon = ([], 0, nil)
        }

        return assembleFallbackAgentRetro(
            byLayer: findings.0,
            distinctSessionSample: max(findings.1, horizon.1),
            watermarks: findings.2,
            horizonItems: horizon.0,
            horizonAsOf: horizon.2
        )
    }

    private static func queryFallbackRetroFindings(
        db: OpaquePointer
    ) -> ([String: FallbackLayerStats], Int, [AgentRetroSkillWatermark])? {
        var byLayer: [String: FallbackLayerStats] = [:]
        var distinctSessionSample = 0
        let popSQL = """
        WITH anchor AS (
            SELECT COALESCE(
                (SELECT MAX(cst_day) FROM fact_agent_retro_finding WHERE cst_day IS NOT NULL),
                date('now', '+8 hours')
            ) AS end_day
        )
        SELECT COUNT(DISTINCT f.session_id)
        FROM fact_agent_retro_finding AS f
        CROSS JOIN anchor AS a
        WHERE f.cst_day BETWEEN date(a.end_day, '-13 days') AND a.end_day;
        """
        var popStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, popSQL, -1, &popStmt, nil) == SQLITE_OK, let popStmt else { return nil }
        defer { sqlite3_finalize(popStmt) }
        let popRC = sqlite3_step(popStmt)
        if popRC == SQLITE_ROW {
            distinctSessionSample = max(0, Int(sqlite3_column_int64(popStmt, 0)))
        } else if popRC != SQLITE_DONE {
            return nil
        }

        let layerSQL = """
        WITH anchor AS (
            SELECT COALESCE(
                (SELECT MAX(cst_day) FROM fact_agent_retro_finding WHERE cst_day IS NOT NULL),
                date('now', '+8 hours')
            ) AS end_day
        )
        SELECT f.layer_key,
               SUM(CASE WHEN f.is_post_fix = 0 THEN f.occurrence_count ELSE 0 END),
               SUM(CASE WHEN f.is_post_fix = 1 THEN f.occurrence_count ELSE 0 END),
               COUNT(DISTINCT f.session_id),
               MAX(f.role_key), MAX(f.skill), MAX(f.skill_version), MAX(f.cst_day)
        FROM fact_agent_retro_finding AS f
        CROSS JOIN anchor AS a
        WHERE f.cst_day BETWEEN date(a.end_day, '-13 days') AND a.end_day
        GROUP BY f.layer_key;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, layerSQL, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }
        while true {
            let stepRC = sqlite3_step(stmt)
            if stepRC == SQLITE_DONE { break }
            guard stepRC == SQLITE_ROW else { return nil }
            guard let kPtr = sqlite3_column_text(stmt, 0) else { continue }
            let key = String(cString: kPtr)
            byLayer[key] = FallbackLayerStats(
                pre: max(0, Int(sqlite3_column_int64(stmt, 1))),
                post: max(0, Int(sqlite3_column_int64(stmt, 2))),
                sessions: max(0, Int(sqlite3_column_int64(stmt, 3))),
                role: sqlite3_column_text(stmt, 4).map { String(cString: $0) },
                skill: sqlite3_column_text(stmt, 5).map { String(cString: $0) },
                ver: sqlite3_column_text(stmt, 6).map { String(cString: $0) },
                asOf: sqlite3_column_text(stmt, 7).map { String(cString: $0) }
            )
        }
        guard let watermarks = queryFallbackRetroWatermarks(db: db) else { return nil }
        return (byLayer, distinctSessionSample, watermarks)
    }

    private static func queryFallbackRetroWatermarks(db: OpaquePointer) -> [AgentRetroSkillWatermark]? {
        let wmSQL = """
        WITH anchor AS (
            SELECT COALESCE(
                (SELECT MAX(cst_day) FROM fact_agent_retro_finding WHERE cst_day IS NOT NULL),
                date('now', '+8 hours')
            ) AS end_day
        ),
        windowed AS (
            SELECT f.skill, f.skill_version, f.is_post_fix, f.occurrence_count, f.cst_day, f.rowid AS rid
            FROM fact_agent_retro_finding AS f
            CROSS JOIN anchor AS a
            WHERE f.cst_day BETWEEN date(a.end_day, '-29 days') AND a.end_day
        ),
        latest_ver AS (
            SELECT w.skill,
                   w.skill_version,
                   ROW_NUMBER() OVER (
                       PARTITION BY w.skill
                       ORDER BY CASE WHEN w.skill_version IS NOT NULL AND w.skill_version != '' THEN 0 ELSE 1 END ASC,
                                w.cst_day DESC, w.rid DESC
                   ) AS rn
            FROM windowed AS w
        )
        SELECT w.skill,
               lv.skill_version,
               SUM(CASE WHEN w.is_post_fix = 0 THEN w.occurrence_count ELSE 0 END),
               SUM(CASE WHEN w.is_post_fix = 1 THEN w.occurrence_count ELSE 0 END),
               MAX(w.cst_day)
        FROM windowed AS w
        LEFT JOIN latest_ver AS lv ON lv.skill = w.skill AND lv.rn = 1
        GROUP BY w.skill, lv.skill_version
        ORDER BY SUM(CASE WHEN w.is_post_fix = 1 THEN w.occurrence_count ELSE 0 END) DESC,
                 SUM(w.occurrence_count) DESC, w.skill ASC;
        """
        var watermarks: [AgentRetroSkillWatermark] = []
        var wmStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, wmSQL, -1, &wmStmt, nil) == SQLITE_OK, let wmStmt else { return nil }
        defer { sqlite3_finalize(wmStmt) }
        while true {
            let stepRC = sqlite3_step(wmStmt)
            if stepRC == SQLITE_DONE { break }
            guard stepRC == SQLITE_ROW else { return nil }
            guard let skPtr = sqlite3_column_text(wmStmt, 0) else { continue }
            let sk = String(cString: skPtr)
            let ver = sqlite3_column_text(wmStmt, 1).map { String(cString: $0) }
            let pre = max(0, Int(sqlite3_column_int64(wmStmt, 2)))
            let post = max(0, Int(sqlite3_column_int64(wmStmt, 3)))
            let asOf = sqlite3_column_text(wmStmt, 4).map { String(cString: $0) }
            let status = classifyFallbackWatermarkStatus(pre: pre, post: post, version: ver)
            watermarks.append(AgentRetroSkillWatermark(skill: sk, skillVersion: ver, preFixCount: pre, postFixCount: post, status: status, sourceAsOf: asOf))
        }
        return watermarks
    }

    private static func classifyFallbackWatermarkStatus(pre: Int, post: Int, version: String?) -> String {
        if post > 0 && pre > 0 { return post >= pre ? "regressed" : "observing" }
        if post > 0 { return "regressed" }
        if pre > 0 { return "improved" }
        return version != nil ? "baseline" : "observing"
    }

    private static func queryFallbackHorizonWaste(db: OpaquePointer) -> ([AgentHorizonWasteItem], Int, String?)? {
        var popSessions = 0
        let popSQL = """
        WITH anchor AS (
            SELECT COALESCE(
                (SELECT MAX(cst_day) FROM fact_agent_horizon_waste WHERE cst_day IS NOT NULL),
                date('now', '+8 hours')
            ) AS end_day
        )
        SELECT COUNT(DISTINCT w.session_id)
        FROM fact_agent_horizon_waste AS w
        CROSS JOIN anchor AS a
        WHERE w.cst_day BETWEEN date(a.end_day, '-13 days') AND a.end_day;
        """
        var popStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, popSQL, -1, &popStmt, nil) == SQLITE_OK, let popStmt else { return nil }
        defer { sqlite3_finalize(popStmt) }
        let popRC = sqlite3_step(popStmt)
        if popRC == SQLITE_ROW {
            popSessions = max(0, Int(sqlite3_column_int64(popStmt, 0)))
        } else if popRC != SQLITE_DONE {
            return nil
        }

        let hzSQL = """
        WITH anchor AS (
            SELECT COALESCE(
                (SELECT MAX(cst_day) FROM fact_agent_horizon_waste WHERE cst_day IS NOT NULL),
                date('now', '+8 hours')
            ) AS end_day
        )
        SELECT w.category_key, w.role_key, w.skill, SUM(w.wasted_turns), SUM(w.wasted_tokens), ROUND(SUM(w.duration_sec), 1), MAX(w.cst_day)
        FROM fact_agent_horizon_waste AS w
        CROSS JOIN anchor AS a
        WHERE w.cst_day BETWEEN date(a.end_day, '-13 days') AND a.end_day
        GROUP BY w.category_key, w.role_key, w.skill
        ORDER BY SUM(w.wasted_tokens) DESC, SUM(w.wasted_turns) DESC;
        """
        var hzStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, hzSQL, -1, &hzStmt, nil) == SQLITE_OK, let hzStmt else { return nil }
        defer { sqlite3_finalize(hzStmt) }
        var rawRows: [FallbackHorizonRawRow] = []
        var grandTokens: UInt64 = 0
        var horizonAsOf: String?
        while true {
            let stepRC = sqlite3_step(hzStmt)
            if stepRC == SQLITE_DONE { break }
            guard stepRC == SQLITE_ROW else { return nil }
            let row = FallbackHorizonRawRow(
                cat: sqlite3_column_text(hzStmt, 0).map { String(cString: $0) } ?? "context_carry",
                rkey: sqlite3_column_text(hzStmt, 1).map { String(cString: $0) } ?? "writer",
                skill: sqlite3_column_text(hzStmt, 2).map { String(cString: $0) } ?? "unmeasured",
                turns: max(0, Int(sqlite3_column_int64(hzStmt, 3))),
                toks: UInt64(max(0, sqlite3_column_int64(hzStmt, 4))),
                dur: max(0, sqlite3_column_double(hzStmt, 5))
            )
            if let dPtr = sqlite3_column_text(hzStmt, 6) {
                let dStr = String(cString: dPtr)
                if horizonAsOf == nil || dStr > (horizonAsOf ?? "") { horizonAsOf = dStr }
            }
            grandTokens = saturatingAddUInt64(grandTokens, row.toks)
            rawRows.append(row)
        }
        let items = rawRows.map { row -> AgentHorizonWasteItem in
            let (zh, en) = defaultHorizonCategoryLabels(for: row.cat)
            let pct = grandTokens > 0 ? (100.0 * Double(row.toks) / Double(grandTokens)) : 0
            return AgentHorizonWasteItem(
                categoryKey: row.cat, labelZh: zh, labelEn: en, roleKey: row.rkey,
                roleLabelZh: defaultRoleLabelZh(for: row.rkey), roleLabelEn: defaultRoleLabelEn(for: row.rkey),
                skill: row.skill, wastedTurns: row.turns, wastedTokens: row.toks, durationSec: row.dur, tokenSharePct: pct
            )
        }
        return (items, popSessions, horizonAsOf)
    }

    private static func assembleFallbackAgentRetro(
        byLayer: [String: FallbackLayerStats],
        distinctSessionSample: Int,
        watermarks: [AgentRetroSkillWatermark],
        horizonItems: [AgentHorizonWasteItem],
        horizonAsOf: String?
    ) -> AgentRetroWorkbenchSummary {
        var preTotal = 0
        var postTotal = 0
        var asOfCandidates: [String] = horizonAsOf.map { [$0] } ?? []
        let layers = fallbackRetroLayerMeta.map { meta -> AgentRetroLayerRow in
            let row = byLayer[meta.key]
            let pre = row?.pre ?? 0
            let post = row?.post ?? 0
            preTotal = saturatingAddInt(preTotal, pre)
            postTotal = saturatingAddInt(postTotal, post)
            if let asOf = row?.asOf { asOfCandidates.append(asOf) }
            let rKey = row?.role
            return AgentRetroLayerRow(
                layerKey: meta.key, labelZh: meta.zh, labelEn: meta.en,
                preFixCount: pre, postFixCount: post, totalCount: saturatingAddInt(pre, post),
                affectedSessions: row?.sessions ?? 0, topRoleKey: rKey,
                topRoleLabelZh: rKey.map(defaultRoleLabelZh), topRoleLabelEn: rKey.map(defaultRoleLabelEn),
                topSkill: row?.skill, topSkillVersion: row?.ver
            )
        }
        let hasObserved = preTotal > 0 || postTotal > 0 || !horizonItems.isEmpty
        let sample = distinctSessionSample > 0
            ? distinctSessionSample
            : (hasObserved ? max(1, horizonItems.count) : 0)
        let cov: String
        if sample == 0 && preTotal == 0 && postTotal == 0 && horizonItems.isEmpty {
            cov = "unknown"
        } else if ((preTotal > 0 || postTotal > 0) && horizonItems.isEmpty) || (!horizonItems.isEmpty && preTotal == 0 && postTotal == 0) {
            cov = "partial"
        } else {
            cov = "healthy"
        }
        return AgentRetroWorkbenchSummary(
            coverageStatus: cov,
            sampleSize: sample,
            sourceAsOf: asOfCandidates.max(),
            windowCST: "14d",
            preFixTotal: preTotal,
            postFixTotal: postTotal,
            layers: layers,
            horizonWaste: AgentHorizonWasteSummary(
                wastedTurnsTotal: horizonItems.reduce(0) { saturatingAddInt($0, $1.wastedTurns) },
                wastedTokensTotal: horizonItems.reduce(UInt64(0)) { saturatingAddUInt64($0, $1.wastedTokens) },
                items: horizonItems
            ),
            skillWatermarks: watermarks
        )
    }

    private static func defaultHorizonCategoryLabels(for key: String) -> (String, String) {
        switch key {
        case "context_carry": return ("只读状态轮询可收编脚本", "Read-Only Status Polling Scriptable")
        case "wakeup_parallelism": return ("唤醒延迟与串行排队", "Wakeup Lag & Serial Queueing")
        case "rework_verify": return ("缺内环快测致外环返工", "Outer-Loop Rework Missing Fast Check")
        case "fatigue_inflection": return ("重复全量重读可改增量", "Repeated Full Re-Reads Replaceable by Delta")
        case "steering_overkill": return ("高阶模型做机械活可降档", "High-Tier Model Mechanical Work Downgradable")
        default: return ("长程上下文损耗", "Long-Horizon Context Waste")
        }
    }

    private static func queryFallbackRoleRows(db: OpaquePointer) -> [String: AgentRoleEfficiencyRow] {
        let roleSQL = """
        SELECT
            CASE
                WHEN lower(role_name) IN ('m3', 'm3_assistant') THEN 'm3'
                WHEN lower(role_name) IN ('m2', 'm2_dispatcher', 'dispatcher') THEN 'm2'
                WHEN lower(role_name) LIKE '%steering%' OR lower(role_name) IN ('m1', 'planner', 'team_lead') THEN 'm1'
                WHEN lower(role_name) LIKE '%designer%' THEN 'designer'
                WHEN lower(role_name) LIKE '%reviewer%' THEN 'reviewer'
                WHEN lower(role_name) LIKE '%explorer%' THEN 'explorer'
                WHEN lower(role_name) LIKE '%pr_monitor%' OR lower(role_name) LIKE '%pr monitor%' OR lower(role_name) = 'prmon' THEN 'pr_monitor'
                ELSE 'writer'
            END AS rkey,
            COUNT(*), COUNT(DISTINCT goal_uid), COUNT(DISTINCT goal_uid || ':' || task_id),
            SUM(CASE WHEN round_no IN (1, 10) AND COALESCE(UPPER(v5_verdict), '') != 'FAIL' THEN 1 ELSE 0 END),
            SUM(CASE WHEN round_no = 2 OR (round_no = 1 AND COALESCE(UPPER(v5_verdict), '') = 'FAIL') THEN 1 ELSE 0 END),
            SUM(CASE WHEN round_no >= 3 AND round_no != 10 THEN 1 ELSE 0 END)
        FROM fact_gtt_task_run GROUP BY rkey;
        """
        var byRole: [String: AgentRoleEfficiencyRow] = [:]
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, roleSQL, -1, &stmt, nil) == SQLITE_OK, let stmt else { return byRole }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let keyPtr = sqlite3_column_text(stmt, 0) else { continue }
            let key = String(cString: keyPtr)
            let runs = Int(max(sqlite3_column_int64(stmt, 1), 0))
            let goals = Int(max(sqlite3_column_int64(stmt, 2), 0))
            let tasks = Int(max(sqlite3_column_int64(stmt, 3), 0))
            let r1 = Int(max(sqlite3_column_int64(stmt, 4), 0))
            let r2 = Int(max(sqlite3_column_int64(stmt, 5), 0))
            let r3p = Int(max(sqlite3_column_int64(stmt, 6), 0))
            let evalTotal = r1 + r2 + r3p
            byRole[key] = AgentRoleEfficiencyRow(
                roleKey: key,
                roleLabel: defaultRoleLabelZh(for: key),
                roleLabelEn: defaultRoleLabelEn(for: key),
                runsCount: runs,
                goalsCount: goals,
                tasksCount: tasks,
                r1Count: r1,
                r2Count: r2,
                r3PlusCount: r3p,
                r1PassRate: evalTotal > 0 ? Double(r1) / Double(evalTotal) : nil
            )
        }
        return byRole
    }

    private static func queryFallbackDailyPoints(db: OpaquePointer) -> [AgentDailyEfficiencyPoint] {
        let dailySQL = """
        SELECT cst_day,
               COUNT(DISTINCT CASE WHEN evt_type IN ('GOAL_DONE', 'PR_MERGED') THEN goal_uid END),
               COUNT(DISTINCT CASE WHEN evt_type IN ('DONE', 'TASK_DONE', 'REVIEW_PASS') AND task_id IS NOT NULL THEN goal_uid || ':' || task_id END),
               SUM(CASE WHEN evt_type IN ('TASK_BLOCKED', 'INPUT_BLOCKED', 'NEED_GO', 'REVIEW_FAIL') THEN 1 ELSE 0 END)
        FROM fact_gtt_event WHERE cst_day IS NOT NULL
        GROUP BY cst_day ORDER BY cst_day DESC LIMIT 14;
        """
        var dailyPoints: [AgentDailyEfficiencyPoint] = []
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, dailySQL, -1, &stmt, nil) == SQLITE_OK, let stmt else { return dailyPoints }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let dayPtr = sqlite3_column_text(stmt, 0) else { continue }
            let day = String(cString: dayPtr)
            let goals = Int(max(sqlite3_column_int64(stmt, 1), 0))
            let tasks = Int(max(sqlite3_column_int64(stmt, 2), 0))
            let blocked = Int(max(sqlite3_column_int64(stmt, 3), 0))
            dailyPoints.append(
                AgentDailyEfficiencyPoint(
                    day: day,
                    goalsCompleted: goals,
                    tasksCompleted: tasks,
                    r1Count: tasks,
                    r1PassRate: tasks > 0 ? 1.0 : nil,
                    blockedEvents: blocked
                )
            )
        }
        dailyPoints.reverse()
        return dailyPoints
    }

    private static func defaultRoleLabelZh(for key: String) -> String {
        switch key {
        case "m3": return "总控协调"
        case "m2": return "话题编排"
        case "m1": return "Goal 主控 (TL)"
        case "designer": return "视觉设计 (Designer)"
        case "writer": return "编码实现 (Writer)"
        case "reviewer": return "独立审查 (Reviewer)"
        case "explorer": return "代码探查 (Explorer)"
        case "pr_monitor": return "交付监控 (PR Monitor)"
        default: return key
        }
    }

    private static func defaultRoleLabelEn(for key: String) -> String {
        switch key {
        case "m3": return "Top-Level Coordinator"
        case "m2": return "Topic Dispatcher"
        case "m1": return "Goal Lead (TL)"
        case "designer": return "Visual Design (Designer)"
        case "writer": return "Code Implementation (Writer)"
        case "reviewer": return "Independent Review (Reviewer)"
        case "explorer": return "Code Exploration (Explorer)"
        case "pr_monitor": return "Delivery Monitor (PR Monitor)"
        default: return key
        }
    }

    private static func populateMagpieEfficiencySummary(_ summary: inout LiveEfficiencySummary, magpieURL: URL) {
        let text = readTailLines(of: magpieURL)
        guard !text.isEmpty else { return }
        var ttfts: [Int] = [], totalIn: UInt64 = 0, totalCR: UInt64 = 0, totalAll: UInt64 = 0, steeringAll: UInt64 = 0
        for line in text.split(separator: "\n").suffix(2000) {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let inT = (obj["in"] as? NSNumber)?.uint64Value ?? 0
            let outT = (obj["out"] as? NSNumber)?.uint64Value ?? 0
            let crT = (obj["cache_read"] as? NSNumber)?.uint64Value ?? 0
            let req = (obj["req"] as? String) ?? (obj["model"] as? String) ?? ""
            let tok = inT + outT + crT
            totalIn += inT; totalCR += crT; totalAll += tok
            if req.contains("steering") { steeringAll += tok }
            if let ttft = (obj["ttft_ms"] as? NSNumber)?.intValue, ttft > 0 { ttfts.append(ttft) }
        }
        if !ttfts.isEmpty {
            ttfts.sort()
            summary.p90TTFTSeconds = Double(ttfts[Int(Double(ttfts.count) * 0.9)]) / 1000.0
        }
        if (totalIn + totalCR) > 0 { summary.cacheHitRate = Double(totalCR) / Double(totalIn + totalCR) }
        if totalAll > 0 { summary.steeringTokenShare = Double(steeringAll) / Double(totalAll) }
    }

    public static func loadLiveImprovementActionItems(
        homeURL: URL? = nil,
        acknowledgedActionIDs: Set<String> = []
    ) -> [DashboardActionItem] {
        guard isLiveEnvironment || homeURL != nil else { return [] }
        let home = homeURL ?? LiveMenuBarSystemStatusProvider.realUserHomeDirectoryURL()
        let sources = JobActionsSources.load(
            home: home,
            jobs: ScheduledPulseRegistry.jobs,
            include: isPersonalJobAction
        ) { url, limit in
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else {
                throw CocoaError(.fileReadUnsupportedScheme)
            }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            return try handle.read(upToCount: limit) ?? Data()
        }
        // Registered producer output is authoritative. Missing/filtered sources do not
        // reopen local proposals or warehouse work data as a second action writer.
        return mapJobActions(sources.actions, acknowledgedActionIDs: acknowledgedActionIDs)
    }

    private static let personalActionSources: Set<String> = ["Learning", "Linear", "Retro", "retro-loop", "CI Improve", "GTT Blocker", "PR & CI"]
    static func isPersonalJobAction(_ action: JobActionsAction) -> Bool {
        guard !["work", "work-business", "work_only"].contains(action.scope?.lowercased() ?? ""),
              !action.labels.contains(where: { ["work", "work-business", "work_only"].contains($0.lowercased()) }) else { return false }
        return isPersonalAction(source: action.source, title: action.title + " " + action.descriptionMd,
                         ref: [action.ref, action.url].compactMap { $0 }.joined(separator: " "),
                         project: ([action.project, action.scope].compactMap { $0 } + action.labels).joined(separator: " "))
    }

    private static func isPersonalAction(source: String?, title: String, ref: String?, project: String? = nil) -> Bool {
        let haystack = [source, title, ref, project].compactMap { $0?.lowercased() }.joined(separator: " ")
        let workTokens = #"(?<![\p{L}\p{N}])(?:bing|flightbook|ado|teams|mail_inbox|work_teams_bridge)(?![\p{L}\p{N}])"#
        guard !haystack.contains("msft.ghe.com"), haystack.range(of: workTokens, options: .regularExpression) == nil else { return false }
        let normalizedSource = source?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let normalizedRef = ref?.lowercased() ?? ""
        return personalActionSources.contains(normalizedSource)
            || normalizedRef.hasPrefix("learning-topic://")
            || normalizedRef.hasPrefix("knowledge://")
            || normalizedRef.hasPrefix("proposal://")
            || normalizedRef.hasPrefix("skill-roi://")
            || normalizedRef.hasPrefix("retro://")
            || normalizedRef.hasPrefix("linear://")
    }

    public static func parseUnifiedActionItems(
        fromURL actionsURL: URL,
        acknowledgedActionIDs: Set<String> = []
    ) -> [DashboardActionItem] {
        guard let data = try? Data(contentsOf: actionsURL),
              let decoded = try? JobActionsSources.decode(data, jobID: "aidata-digest", include: isPersonalJobAction) else {
            return []
        }
        return mapJobActions(decoded, acknowledgedActionIDs: acknowledgedActionIDs)
    }

    private static func mapJobActions(
        _ actions: [JobActionsAction],
        acknowledgedActionIDs: Set<String>
    ) -> [DashboardActionItem] {
        let mappedItems = actions.compactMap { action -> DashboardActionItem? in
            let isPreviewNoise = action.subCategory?.uppercased() == "EVAL_NOT_WORTHY_PREVIEW"
                && action.worthExtracting == false
            guard !isPreviewNoise else { return nil }
            let status = DashboardActionStatus.from(rawStatus: action.status, isCompleted: false)
            let priority = DashboardActionPriority.from(rawPriority: action.priority)
            let sourceTag = (action.source?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? ""
            guard isPersonalJobAction(action) else { return nil }
            let rawDesc = action.description.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanSummary = cleanActionDescription(rawDesc, title: action.title, ref: action.ref)
            let urlStr = (action.url?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            let mappedControls = action.controls.compactMap { ctrl -> ScheduledJobActionControl? in
                guard let kind = ScheduledJobActionControlKind(rawValue: ctrl.kind.rawValue) else { return nil }
                return ScheduledJobActionControl(
                    id: ctrl.id,
                    kind: kind,
                    title: ctrl.title,
                    options: ctrl.options,
                    maxLength: ctrl.maxLength
                )
            }
            return DashboardActionItem(
                id: action.id,
                title: action.title,
                summary: cleanSummary.isEmpty ? action.title : cleanSummary,
                sourceTag: sourceTag,
                cliFilter: .all,
                priority: priority,
                status: status,
                isCompleted: status == .done,
                command: nil,
                externalURLString: urlStr,
                backingCardId: "scheduled-pulse/\(action.jobID)",
                backingItemRef: action.ref ?? "\(action.jobID):\(action.id)",
                jobID: ScheduledPulseJobID(rawValue: action.jobID) ?? .aidataDigest,
                controls: mappedControls,
                labels: action.labels,
                project: action.project,
                parentIssueKey: action.parentIssue?.identifier,
                parentIssueTitle: action.parentIssue?.title,
                parentIssueURL: action.parentIssue?.url,
                topicID: action.topicID,
                topicCatalog: loadTopicCatalog(),
                domain: action.domain.flatMap { DashboardActionDomain(rawValue: $0) },
                topicKey: action.topicKey,
                originRef: action.originRef,
                revision: action.revision,
                whyNow: action.whyNow,
                sourceURI: action.sourceURI,
                coverageRefs: action.coverageRefs,
                evidence: action.evidence,
                freshness: action.freshness
            )
        }
        return deduplicatingLinearContainerRows(mappedItems)
    }

    private static func deduplicatingLinearContainerRows(_ items: [DashboardActionItem]) -> [DashboardActionItem] {
        let childParentKeys: Set<String> = Set(items.compactMap { item in
            guard let parentKey = item.parentIssueKey?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
                  linearIssueKey(for: item) != parentKey else { return nil }
            return parentKey
        })
        guard !childParentKeys.isEmpty else { return items }
        return items.filter { item in
            guard item.isLinearNative,
                  let issueKey = linearIssueKey(for: item),
                  childParentKeys.contains(issueKey) else { return true }
            if issueKey == "TIA-83" { return false }
            return !(issueKey == "TIA-76" || issueKey == "TIA-20") || item.status != .inProgress
        }
    }

    private static func linearIssueKey(for item: DashboardActionItem) -> String? {
        if let ref = item.backingItemRef, ref.lowercased().hasPrefix("linear://") {
            return String(ref.dropFirst("linear://".count)).uppercased()
        }
        if item.id.lowercased().hasPrefix("linear-") {
            return String(item.id.dropFirst("linear-".count)).uppercased()
        }
        return item.displayRefLabel?.uppercased()
    }

    private static func cleanActionDescription(_ raw: String, title: String, ref: String?) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["[triage] ", "[blocked] ", "[in_progress] ", "[done] ", "[todo] "]
            where cleaned.lowercased().hasPrefix(prefix) {
            cleaned = String(cleaned.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let ref, ref.hasPrefix("linear://") {
            let issueKey = String(ref.dropFirst("linear://".count))
            if cleaned.hasPrefix("\(issueKey) ") {
                cleaned = String(cleaned.dropFirst(issueKey.count + 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return cleaned
    }

    public static func parsePendingProposals(fromURL proposalsURL: URL) -> [DashboardActionItem] {
        guard let text = try? String(contentsOf: proposalsURL, encoding: .utf8) else { return [] }
        var byId: [String: [String: Any]] = [:], order: [String] = [], items: [DashboardActionItem] = []
        for line in text.split(separator: "\n") {
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let pid = (obj["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !pid.isEmpty else { continue }
            if byId[pid] == nil { order.append(pid) }
            var merged = byId[pid] ?? [:]
            for (k, v) in obj { merged[k] = v }
            byId[pid] = merged
        }
        for pid in order {
            guard let obj = byId[pid], ((obj["status"] as? String)?.lowercased() ?? "pending") == "pending",
                  let title = obj["title"] as? String, !title.isEmpty else { continue }
            let detail = (obj["detail"] as? String) ?? ""
            let agent = (obj["agent"] as? String) ?? "retro-loop"
            let ref = obj["ref"] as? String
            guard isPersonalAction(source: agent, title: title, ref: ref) else { continue }
            let rawPrio = ((obj["priority"] as? String) ?? "high").lowercased()
            let prio: DashboardActionPriority = rawPrio == "high" ? .p0 : (rawPrio == "medium" ? .p1 : .p2)
            let escaped = title.replacingOccurrences(of: "\"", with: "\\\"")
            items.append(DashboardActionItem(
                id: "proposal-\(pid)", title: title, summary: detail.isEmpty ? "Proposed by \(agent)" : detail,
                sourceTag: agent, cliFilter: .all, priority: prio, isCompleted: false,
                command: "python3 ~/Development/user-skills/skills/team-lead/scripts/linear-sync.py idea --title \"\(escaped)\" --mode auto",
                backingCardId: "proposals", backingItemRef: "proposal://\(pid)"
            ))
        }
        return items
    }

    private static func querySlowCIActionItems(whURL: URL) -> [DashboardActionItem] {
        guard let db = openReadOnlySQLite(path: whURL.path) else { return [] }
        defer { sqlite3_close(db) }
        let sql = """
        SELECT repo_key, job_name, COUNT(*), ROUND(AVG(exec_sec), 0), ROUND(AVG(queue_wait_sec), 0)
        FROM fact_ci_job_run GROUP BY repo_key, job_name
        HAVING COUNT(*) >= 3 AND (AVG(exec_sec) > 600 OR AVG(queue_wait_sec) > 120)
        ORDER BY AVG(exec_sec) + AVG(queue_wait_sec) DESC LIMIT 4;
        """
        var stmt: OpaquePointer?, items: [DashboardActionItem] = []
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            let repo = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
            let job = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            guard isPersonalAction(source: "CI Improve", title: "\(repo) \(job)", ref: "repo://\(repo)", project: repo) else { continue }
            let runs = Int(sqlite3_column_int64(stmt, 2)), avgExec = Int(sqlite3_column_int64(stmt, 3)), avgWait = Int(sqlite3_column_int64(stmt, 4))
            let execMin = String(format: "%.1fm", Double(avgExec) / 60.0), waitMin = String(format: "%.1fm", Double(avgWait) / 60.0)
            let slug = "\(repo)-\(job)".replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: " ", with: "-")
            let title = avgExec > 600 ? "CI 超 10m 保底线：\(repo) · \(job) 平均 \(execMin)" : "Runner 排队拥堵：\(repo) · \(job) 平均排队 \(waitMin)"
            items.append(DashboardActionItem(
                id: "ci-improve-\(slug)", title: title,
                summary: "样本 \(runs) 次 · 平均执行 \(execMin) · 平均排队 \(waitMin)。建议启用编译缓存或合并单 Runner 并发 Job。",
                sourceTag: "CI Improve", cliFilter: .all, priority: avgExec > 900 ? .p0 : .p1, isCompleted: false,
                command: "python3 ~/Development/user-skills/skills/retro-loop/scripts/retro_story_engine.py discover"
            ))
        }
        return items
    }

}
#endif
