// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "./RWACalculatorEngine.sol";

/**
 * @title RWAValuationOracle - Real-time RWA Pricing & Risk Assessment
 * @notice Provides institutional-grade valuation for water rights, energy assets, and carbon credits
 * @dev Integrates with multiple data sources and risk models for accurate pricing
 */
contract RWAValuationOracle is 
    Initializable,
    AccessControlUpgradeable,
    ReentrancyGuardUpgradeable,
    UUPSUpgradeable
{
    // ========== ROLES ==========
    bytes32 public constant ORACLE_FEEDER_ROLE = keccak256("ORACLE_FEEDER_ROLE");
    bytes32 public constant VALUATION_OFFICER_ROLE = keccak256("VALUATION_OFFICER_ROLE");
    bytes32 public constant RISK_ASSESSOR_ROLE = keccak256("RISK_ASSESSOR_ROLE");

    // ========== CONSTANTS ==========
    uint256 public constant PRECISION = 1e18;
    uint256 public constant MAX_STALENESS = 24 hours;
    uint256 public constant MAX_PRICE_DEVIATION = 2000; // 20%

    // ========== ASSET TYPES ==========
    enum AssetClass {
        WATER_RIGHTS,
        CARBON_CREDITS,
        RENEWABLE_ENERGY_CERTIFICATES,
        ENERGY_DERIVATIVES,
        COMMODITY_DERIVATIVES,
        ESG_CERTIFICATES
    }

    enum ValuationMethod {
        COMPARABLE_SALES,
        INCOME_APPROACH,
        COST_APPROACH,
        MARKET_MULTIPLE,
        DISCOUNTED_CASH_FLOW,
        MONTE_CARLO,
        BLACK_SCHOLES,
        BINOMIAL_MODEL
    }

    // ========== VALUATION STRUCTURES ==========
    struct AssetValuation {
        uint256 fairValue;              // Fair value in USD (18 decimals)
        uint256 liquidationValue;       // Forced sale value
        uint256 confidence;             // Confidence level (0-100)
        ValuationMethod method;         // Valuation methodology
        uint256 lastUpdated;           // Timestamp of last update
        bytes32 dataSourceHash;        // Hash of data sources used
        bool isActive;                 // Whether valuation is current
    }

    struct MarketData {
        uint256 spotPrice;             // Current spot price
        uint256 bid;                   // Bid price
        uint256 ask;                   // Ask price
        uint256 volume24h;             // 24h trading volume
        uint256 volatility;            // Annualized volatility
        uint256 lastTrade;             // Last trade timestamp
        uint256 marketCap;             // Market capitalization
        uint256 liquidityScore;        // Liquidity assessment (0-100)
    }

    struct RiskMetrics {
        uint256 var95;                 // Value at Risk 95%
        uint256 var99;                 // Value at Risk 99%
        uint256 expectedShortfall;     // Expected Shortfall
        uint256 maxDrawdown;           // Maximum drawdown
        uint256 sharpeRatio;           // Risk-adjusted return
        uint256 correlationRisk;       // Correlation with market
        uint256 concentrationRisk;     // Single asset concentration
        uint256 liquidityRisk;         // Liquidity risk score
    }

    struct WaterRightsData {
        uint256 acreFootage;           // Acre-feet of water rights
        uint256 annualAllocation;      // Annual allocation
        uint256 priority;              // Water right priority (1 = senior)
        uint256 transferability;       // Transferability score (0-100)
        bytes32 jurisdiction;          // Legal jurisdiction
        uint256 droughtRisk;           // Drought risk factor
        uint256 regulatoryRisk;        // Regulatory risk score
        bool isPerpetual;              // Whether right is perpetual
    }

    struct CarbonCreditData {
        uint256 vintage;               // Credit vintage year
        bytes32 registry;              // Registry (VCS, GS, CDM, etc.)
        bytes32 methodology;           // Methodology used
        uint256 projectScore;          // Project quality score
        uint256 additionality;         // Additionality assessment
        uint256 permanence;            // Permanence score
        uint256 cobenefits;           // Co-benefits score
        bool isRetired;               // Retirement status
    }

    // ========== STATE VARIABLES ==========
    RWACalculatorEngine public calculatorEngine;
    
    // Asset valuations
    mapping(bytes32 => AssetValuation) public assetValuations;
    mapping(bytes32 => MarketData) public marketData;
    mapping(bytes32 => RiskMetrics) public riskMetrics;
    
    // Asset-specific data
    mapping(bytes32 => WaterRightsData) public waterRightsData;
    mapping(bytes32 => CarbonCreditData) public carbonCreditData;
    
    // Pricing models and parameters
    mapping(AssetClass => uint256) public volatilityFloors;
    mapping(AssetClass => uint256) public liquidityDiscounts;
    mapping(bytes32 => uint256) public correlationMatrix;
    
    // Oracle configuration
    uint256 public priceDeviationThreshold = 1000; // 10%
    uint256 public minConfidenceLevel = 7500; // 75%
    uint256 public maxVolatility = 10000; // 100%

    // ========== EVENTS ==========
    event AssetValuationUpdated(
        bytes32 indexed assetId,
        uint256 fairValue,
        uint256 confidence,
        ValuationMethod method
    );

    event MarketDataUpdated(
        bytes32 indexed assetId,
        uint256 spotPrice,
        uint256 volatility,
        uint256 volume24h
    );

    event RiskMetricsCalculated(
        bytes32 indexed assetId,
        uint256 var95,
        uint256 var99,
        uint256 liquidityRisk
    );

    event ValuationAlert(
        bytes32 indexed assetId,
        string alertType,
        uint256 currentValue,
        uint256 threshold
    );

    // ========== INITIALIZER ==========
    function initialize(
        address _calculatorEngine,
        address admin
    ) public initializer {
        __AccessControl_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();

        calculatorEngine = RWACalculatorEngine(_calculatorEngine);
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ORACLE_FEEDER_ROLE, admin);
        _grantRole(VALUATION_OFFICER_ROLE, admin);
        
        // Initialize volatility floors
        volatilityFloors[AssetClass.WATER_RIGHTS] = 1500; // 15%
        volatilityFloors[AssetClass.CARBON_CREDITS] = 2500; // 25%
        volatilityFloors[AssetClass.RENEWABLE_ENERGY_CERTIFICATES] = 2000; // 20%
        volatilityFloors[AssetClass.ENERGY_DERIVATIVES] = 3000; // 30%
        
        // Initialize liquidity discounts
        liquidityDiscounts[AssetClass.WATER_RIGHTS] = 2000; // 20%
        liquidityDiscounts[AssetClass.CARBON_CREDITS] = 1500; // 15%
        liquidityDiscounts[AssetClass.RENEWABLE_ENERGY_CERTIFICATES] = 1000; // 10%
    }

    // ========== VALUATION FUNCTIONS ==========

    /**
     * @dev Update asset valuation using specified methodology
     */
    function updateAssetValuation(
        bytes32 assetId,
        AssetClass assetClass,
        uint256 fairValue,
        ValuationMethod method,
        bytes calldata additionalData
    ) external onlyRole(VALUATION_OFFICER_ROLE) {
        
        // Validate price change
        AssetValuation storage current = assetValuations[assetId];
        if (current.isActive) {
            uint256 priceChange = _calculatePriceChange(current.fairValue, fairValue);
            require(priceChange <= MAX_PRICE_DEVIATION, "Price deviation too large");
        }

        // Calculate confidence based on method and data quality
        uint256 confidence = _calculateConfidence(method, additionalData);
        require(confidence >= minConfidenceLevel, "Confidence too low");

        // Calculate liquidation value with discount
        uint256 liquidationValue = (fairValue * (10000 - liquidityDiscounts[assetClass])) / 10000;

        // Update valuation
        assetValuations[assetId] = AssetValuation({
            fairValue: fairValue,
            liquidationValue: liquidationValue,
            confidence: confidence,
            method: method,
            lastUpdated: block.timestamp,
            dataSourceHash: keccak256(additionalData),
            isActive: true
        });

        // Update risk metrics
        _updateRiskMetrics(assetId, assetClass);

        emit AssetValuationUpdated(assetId, fairValue, confidence, method);

        // Check for alerts
        _checkValuationAlerts(assetId, fairValue);
    }

    /**
     * @dev Update market data for an asset
     */
    function updateMarketData(
        bytes32 assetId,
        uint256 spotPrice,
        uint256 bid,
        uint256 ask,
        uint256 volume24h,
        uint256 volatility
    ) external onlyRole(ORACLE_FEEDER_ROLE) {
        
        require(spotPrice > 0, "Invalid spot price");
        require(bid <= spotPrice && spotPrice <= ask, "Invalid bid/ask spread");
        require(volatility <= maxVolatility, "Volatility too high");

        // Calculate liquidity score based on spread and volume
        uint256 spread = ask - bid;
        uint256 spreadPercent = (spread * 10000) / spotPrice;
        uint256 liquidityScore = _calculateLiquidityScore(spreadPercent, volume24h);

        marketData[assetId] = MarketData({
            spotPrice: spotPrice,
            bid: bid,
            ask: ask,
            volume24h: volume24h,
            volatility: volatility,
            lastTrade: block.timestamp,
            marketCap: 0, // Would be calculated based on supply
            liquidityScore: liquidityScore
        });

        emit MarketDataUpdated(assetId, spotPrice, volatility, volume24h);
    }

    /**
     * @dev Specialized water rights valuation
     */
    function valuateWaterRights(
        bytes32 assetId,
        uint256 acreFootage,
        uint256 annualAllocation,
        uint256 priority,
        bytes32 jurisdiction,
        uint256 comparableSalesPrice
    ) external onlyRole(VALUATION_OFFICER_ROLE) returns (uint256 fairValue) {
        
        // Store water rights specific data
        waterRightsData[assetId] = WaterRightsData({
            acreFootage: acreFootage,
            annualAllocation: annualAllocation,
            priority: priority,
            transferability: _assessTransferability(jurisdiction),
            jurisdiction: jurisdiction,
            droughtRisk: _assessDroughtRisk(jurisdiction),
            regulatoryRisk: _assessRegulatoryRisk(jurisdiction),
            isPerpetual: priority <= 10 // Senior rights typically perpetual
        });

        // Calculate base value using comparable sales
        fairValue = (acreFootage * comparableSalesPrice) / PRECISION;

        // Apply priority adjustment (senior rights worth more)
        uint256 priorityMultiplier = priority <= 5 ? 12000 : // 20% premium for senior
                                   priority <= 20 ? 10000 : // No adjustment for mid-tier
                                   8000; // 20% discount for junior
        fairValue = (fairValue * priorityMultiplier) / 10000;

        // Apply risk adjustments
        WaterRightsData storage data = waterRightsData[assetId];
        uint256 riskDiscount = data.droughtRisk + data.regulatoryRisk;
        fairValue = (fairValue * (10000 - riskDiscount)) / 10000;

        // Update valuation
        this.updateAssetValuation(
            assetId,
            AssetClass.WATER_RIGHTS,
            fairValue,
            ValuationMethod.COMPARABLE_SALES,
            abi.encode(acreFootage, priority, jurisdiction)
        );

        return fairValue;
    }

    /**
     * @dev Specialized carbon credit valuation
     */
    function valuateCarbonCredit(
        bytes32 assetId,
        uint256 vintage,
        bytes32 registry,
        bytes32 methodology,
        uint256 basePrice,
        uint256 qualityScore
    ) external onlyRole(VALUATION_OFFICER_ROLE) returns (uint256 fairValue) {
        
        // Store carbon credit specific data
        carbonCreditData[assetId] = CarbonCreditData({
            vintage: vintage,
            registry: registry,
            methodology: methodology,
            projectScore: qualityScore,
            additionality: _assessAdditionality(methodology),
            permanence: _assessPermanence(methodology),
            cobenefits: _assessCobenefits(methodology),
            isRetired: false
        });

        // Start with base market price
        fairValue = basePrice;

        // Apply vintage adjustment (newer credits premium)
        uint256 currentYear = (block.timestamp / 365 days) + 1970;
        if (vintage > currentYear - 2) {
            fairValue = (fairValue * 11000) / 10000; // 10% premium for recent vintage
        } else if (vintage < currentYear - 10) {
            fairValue = (fairValue * 9000) / 10000; // 10% discount for old vintage
        }

        // Apply registry premium/discount
        uint256 registryMultiplier = _getRegistryMultiplier(registry);
        fairValue = (fairValue * registryMultiplier) / 10000;

        // Apply quality adjustments
        CarbonCreditData storage data = carbonCreditData[assetId];
        uint256 qualityMultiplier = 8000 + // Base 80%
            (data.additionality / 10) +     // Up to 10% for additionality
            (data.permanence / 10) +        // Up to 10% for permanence
            (data.cobenefits / 20);         // Up to 5% for co-benefits
        
        fairValue = (fairValue * qualityMultiplier) / 10000;

        // Update valuation
        this.updateAssetValuation(
            assetId,
            AssetClass.CARBON_CREDITS,
            fairValue,
            ValuationMethod.MARKET_MULTIPLE,
            abi.encode(vintage, registry, methodology, qualityScore)
        );

        return fairValue;
    }

    // ========== RISK CALCULATION FUNCTIONS ==========

    /**
     * @dev Calculate comprehensive risk metrics for an asset
     */
    function _updateRiskMetrics(bytes32 assetId, AssetClass assetClass) internal {
        MarketData storage market = marketData[assetId];
        AssetValuation storage valuation = assetValuations[assetId];
        
        if (market.volatility == 0 || valuation.fairValue == 0) return;

        // Calculate VaR (parametric method)
        uint256 var95 = (valuation.fairValue * market.volatility * 165) / (100 * 100); // 1.65 z-score
        uint256 var99 = (valuation.fairValue * market.volatility * 233) / (100 * 100); // 2.33 z-score
        
        // Calculate Expected Shortfall (approximately 1.28x VaR for 99%)
        uint256 expectedShortfall = (var99 * 128) / 100;
        
        // Estimate max drawdown (2x volatility assumption)
        uint256 maxDrawdown = (valuation.fairValue * market.volatility * 2) / 100;
        
        // Calculate liquidity risk based on market data
        uint256 liquidityRisk = market.liquidityScore < 5000 ? 
                               (5000 - market.liquidityScore) / 50 : 0; // 0-100 scale

        riskMetrics[assetId] = RiskMetrics({
            var95: var95,
            var99: var99,
            expectedShortfall: expectedShortfall,
            maxDrawdown: maxDrawdown,
            sharpeRatio: 0, // Would need return data
            correlationRisk: 0, // Would need correlation data
            concentrationRisk: 0, // Would need portfolio context
            liquidityRisk: liquidityRisk
        });

        emit RiskMetricsCalculated(assetId, var95, var99, liquidityRisk);
    }

    // ========== UTILITY FUNCTIONS ==========

    function _calculatePriceChange(uint256 oldPrice, uint256 newPrice) internal pure returns (uint256) {
        if (oldPrice == 0) return 0;
        
        uint256 change = oldPrice > newPrice ? 
            ((oldPrice - newPrice) * 10000) / oldPrice :
            ((newPrice - oldPrice) * 10000) / oldPrice;
            
        return change;
    }

    function _calculateConfidence(
        ValuationMethod method,
        bytes calldata additionalData
    ) internal pure returns (uint256) {
        // Base confidence by method
        if (method == ValuationMethod.COMPARABLE_SALES) return 9000; // 90%
        if (method == ValuationMethod.DISCOUNTED_CASH_FLOW) return 8500; // 85%
        if (method == ValuationMethod.MARKET_MULTIPLE) return 8000; // 80%
        if (method == ValuationMethod.INCOME_APPROACH) return 7500; // 75%
        return 7000; // 70% default
    }

    function _calculateLiquidityScore(
        uint256 spreadPercent,
        uint256 volume24h
    ) internal pure returns (uint256) {
        // Lower spread = higher liquidity
        uint256 spreadScore = spreadPercent > 1000 ? 0 : (1000 - spreadPercent) * 5;
        
        // Higher volume = higher liquidity (logarithmic scale)
        uint256 volumeScore = volume24h > 1000000 * PRECISION ? 5000 :
                             volume24h > 100000 * PRECISION ? 4000 :
                             volume24h > 10000 * PRECISION ? 3000 :
                             volume24h > 1000 * PRECISION ? 2000 : 1000;
        
        return (spreadScore + volumeScore) / 2;
    }

    function _checkValuationAlerts(bytes32 assetId, uint256 currentValue) internal {
        // Check for significant price movements
        AssetValuation storage previous = assetValuations[assetId];
        if (previous.isActive) {
            uint256 change = _calculatePriceChange(previous.fairValue, currentValue);
            if (change > priceDeviationThreshold) {
                emit ValuationAlert(assetId, "LARGE_PRICE_CHANGE", currentValue, priceDeviationThreshold);
            }
        }

        // Check for stale data
        if (block.timestamp - previous.lastUpdated > MAX_STALENESS) {
            emit ValuationAlert(assetId, "STALE_VALUATION", currentValue, MAX_STALENESS);
        }
    }

    // ========== ASSET-SPECIFIC ASSESSMENT FUNCTIONS ==========

    function _assessTransferability(bytes32 jurisdiction) internal pure returns (uint256) {
        // Simplified jurisdiction-based transferability
        if (jurisdiction == keccak256("CALIFORNIA")) return 9000; // 90%
        if (jurisdiction == keccak256("COLORADO")) return 8500; // 85%
        if (jurisdiction == keccak256("NEVADA")) return 8000; // 80%
        return 7000; // 70% default
    }

    function _assessDroughtRisk(bytes32 jurisdiction) internal pure returns (uint256) {
        // Drought risk discount by region
        if (jurisdiction == keccak256("CALIFORNIA")) return 1500; // 15%
        if (jurisdiction == keccak256("ARIZONA")) return 2000; // 20%
        if (jurisdiction == keccak256("NEVADA")) return 1800; // 18%
        return 1000; // 10% default
    }

    function _assessRegulatoryRisk(bytes32 jurisdiction) internal pure returns (uint256) {
        // Regulatory risk discount
        if (jurisdiction == keccak256("CALIFORNIA")) return 1000; // 10%
        return 500; // 5% default
    }

    function _assessAdditionality(bytes32 methodology) internal pure returns (uint256) {
        // Additionality score by methodology
        if (methodology == keccak256("ACM0002")) return 9000; // 90%
        if (methodology == keccak256("AMS-II.D")) return 8500; // 85%
        return 7000; // 70% default
    }

    function _assessPermanence(bytes32 methodology) internal pure returns (uint256) {
        // Permanence score
        if (methodology == keccak256("REDD+")) return 7000; // 70%
        if (methodology == keccak256("AFOLU")) return 6000; // 60%
        return 9000; // 90% for most industrial projects
    }

    function _assessCobenefits(bytes32 methodology) internal pure returns (uint256) {
        // Co-benefits assessment
        return 5000; // 50% default
    }

    function _getRegistryMultiplier(bytes32 registry) internal pure returns (uint256) {
        if (registry == keccak256("VERRA_VCS")) return 10500; // 5% premium
        if (registry == keccak256("GOLD_STANDARD")) return 11000; // 10% premium
        if (registry == keccak256("CDM")) return 9500; // 5% discount
        return 10000; // No adjustment
    }

    // ========== VIEW FUNCTIONS ==========

    function getAssetValuation(bytes32 assetId) external view returns (AssetValuation memory) {
        return assetValuations[assetId];
    }

    function getMarketData(bytes32 assetId) external view returns (MarketData memory) {
        return marketData[assetId];
    }

    function getRiskMetrics(bytes32 assetId) external view returns (RiskMetrics memory) {
        return riskMetrics[assetId];
    }

    function isValuationStale(bytes32 assetId) external view returns (bool) {
        return block.timestamp - assetValuations[assetId].lastUpdated > MAX_STALENESS;
    }

    // ========== ADMIN FUNCTIONS ==========

    function updateThresholds(
        uint256 _priceDeviationThreshold,
        uint256 _minConfidenceLevel,
        uint256 _maxVolatility
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        priceDeviationThreshold = _priceDeviationThreshold;
        minConfidenceLevel = _minConfidenceLevel;
        maxVolatility = _maxVolatility;
    }

    function _authorizeUpgrade(address newImplementation) internal override onlyRole(DEFAULT_ADMIN_ROLE) {}
}