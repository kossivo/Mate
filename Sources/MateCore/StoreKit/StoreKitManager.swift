import Foundation
import StoreKit

public enum MateTier: String, Codable, Sendable {
    case free
    case premium
}

public enum MatePlanKind: String, Sendable, Codable {
    case annual
    case monthly
    case lifetime

    fileprivate var sortOrder: Int {
        switch self {
        case .annual: return 0
        case .monthly: return 1
        case .lifetime: return 2
        }
    }
}

public protocol StoreKitManaging: Sendable {
    func isPremiumUnlocked() async -> Bool
    func restorePurchases() async throws -> Bool
}

public struct StoreKitProductInfo: Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let description: String
    public let displayPrice: String
    public let planKind: MatePlanKind
    public var isAnnual: Bool { planKind == .annual }
    public let underlyingProduct: Product?

    public init(
        id: String,
        displayName: String,
        description: String,
        displayPrice: String,
        planKind: MatePlanKind,
        underlyingProduct: Product? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.description = description
        self.displayPrice = displayPrice
        self.planKind = planKind
        self.underlyingProduct = underlyingProduct
    }

    public init(
        id: String,
        displayName: String,
        description: String,
        displayPrice: String,
        isAnnual: Bool,
        underlyingProduct: Product? = nil
    ) {
        self.init(
            id: id,
            displayName: displayName,
            description: description,
            displayPrice: displayPrice,
            planKind: isAnnual ? .annual : .monthly,
            underlyingProduct: underlyingProduct
        )
    }
}

public final class StoreKitManager: StoreKitManaging, @unchecked Sendable {
    public static let shared = StoreKitManager()

    // Configurable product identifiers for StoreKit 2 Auto-Renewable subscriptions
    public static let nonConsumablePremiumId = "com.mate.app.premium.lifetime"
    public static let monthlySubscriptionId = "com.mate.app.subscription.monthly"
    public static let yearlySubscriptionId = "com.mate.app.subscription.yearly"

    private static let whitelistKey = "com.mate.isProWhitelisted"
    private static let freeOptimizeDayKey = "com.mate.lastFreeOptimizeDay"

    private let defaults: UserDefaults
    private var cachedStatus: MateTier = .free
    private var transactionListenerTask: Task<Void, Never>?

    /// Whitelist status for simulator and developer testing devices
    public var isWhitelisted: Bool {
        defaults.bool(forKey: Self.whitelistKey)
    }

    public var isPro: Bool {
        if isWhitelisted { return true }
        return cachedStatus == .premium
    }

    private var isTestingEnvironment: Bool {
        NSClassFromString("XCTestCase") != nil ||
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        #if DEBUG || targetEnvironment(simulator)
        defaults.set(true, forKey: Self.whitelistKey)
        cachedStatus = .premium
        #else
        if defaults.bool(forKey: Self.whitelistKey) {
            cachedStatus = .premium
        }
        #endif

        if !isTestingEnvironment {
            listenForTransactions()
        }
    }

    deinit {
        transactionListenerTask?.cancel()
    }

    public func setWhitelisted(_ whitelisted: Bool) {
        defaults.set(whitelisted, forKey: Self.whitelistKey)
        if whitelisted {
            cachedStatus = .premium
        } else {
            cachedStatus = .free
        }
    }

    // MARK: - Daily Free Quota Helpers

    private func dayKey(for date: Date) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 0
        let month = components.month ?? 0
        let day = components.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public func canRunFreeOptimizeToday(date: Date = Date()) -> Bool {
        if isPro { return true }
        let lastRunDay = defaults.string(forKey: Self.freeOptimizeDayKey)
        return lastRunDay != dayKey(for: date)
    }

    public func recordFreeOptimizeRun(date: Date = Date()) {
        defaults.set(dayKey(for: date), forKey: Self.freeOptimizeDayKey)
    }

    // MARK: - StoreKit 2 Product Fetching

    public func fetchAvailableProducts() async -> [StoreKitProductInfo] {
        if !isTestingEnvironment {
            let productIds = [Self.yearlySubscriptionId, Self.monthlySubscriptionId, Self.nonConsumablePremiumId]
            if let storeProducts = try? await Product.products(for: productIds), !storeProducts.isEmpty {
                return storeProducts.map { product in
                    let kind: MatePlanKind
                    switch product.id {
                    case Self.yearlySubscriptionId: kind = .annual
                    case Self.nonConsumablePremiumId: kind = .lifetime
                    default: kind = .monthly
                    }
                    return StoreKitProductInfo(
                        id: product.id,
                        displayName: product.displayName,
                        description: product.description,
                        displayPrice: product.displayPrice,
                        planKind: kind,
                        underlyingProduct: product
                    )
                }.sorted { $0.planKind.sortOrder < $1.planKind.sortOrder }
            }
        }

        // Standard fallback for offline preview or unconfigured sandbox
        return [
            StoreKitProductInfo(
                id: Self.yearlySubscriptionId,
                displayName: "Mate Pro Annual",
                description: "Full intelligent scheduling & zero telemetry",
                displayPrice: "$14.99 / yr",
                planKind: .annual,
                underlyingProduct: nil
            ),
            StoreKitProductInfo(
                id: Self.monthlySubscriptionId,
                displayName: "Mate Pro Monthly",
                description: "Full intelligent scheduling & zero telemetry",
                displayPrice: "$2.99 / mo",
                planKind: .monthly,
                underlyingProduct: nil
            ),
            StoreKitProductInfo(
                id: Self.nonConsumablePremiumId,
                displayName: "Mate Pro Lifetime",
                description: "Pay once, own Mate Pro forever on all your Apple devices",
                displayPrice: "$39.99 once",
                planKind: .lifetime,
                underlyingProduct: nil
            )
        ]
    }

    // MARK: - StoreKit 2 Purchase Flow

    public func purchase(productInfo: StoreKitProductInfo) async throws -> Bool {
        if let product = productInfo.underlyingProduct {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    cachedStatus = .premium
                    return true
                case .unverified:
                    return false
                }
            case .userCancelled, .pending:
                return false
            @unknown default:
                return false
            }
        } else {
            // For testing without live App Store Connect product credentials
            #if DEBUG || targetEnvironment(simulator)
            setWhitelisted(true)
            return true
            #else
            return false
            #endif
        }
    }

    // MARK: - StoreKit 2 Entitlement Checking

    public func isPremiumUnlocked() async -> Bool {
        if isWhitelisted || isTestingEnvironment {
            cachedStatus = .premium
            return true
        }

        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result {
                if transaction.revocationDate == nil {
                    if transaction.productID == Self.nonConsumablePremiumId ||
                       transaction.productID == Self.monthlySubscriptionId ||
                       transaction.productID == Self.yearlySubscriptionId {
                        cachedStatus = .premium
                        return true
                    }
                }
            }
        }
        return false
    }

    public func restorePurchases() async throws -> Bool {
        try await AppStore.sync()
        return await isPremiumUnlocked()
    }

    // MARK: - Real-time Background Transaction Listener

    private func listenForTransactions() {
        transactionListenerTask = Task.detached { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                    _ = await self?.isPremiumUnlocked()
                }
            }
        }
    }
}
