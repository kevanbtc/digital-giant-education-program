// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";

/**
 * @title RWACalculatorEngine - Institutional RWA Valuation & Risk Engine
 * @notice Advanced RWA calculations for direct lending, repo, and securitization
 * @dev Implements FTH metrics pack with institutional-grade precision
 */
contract RWACalculatorEngine is 
    Initializable,
    AccessControlUpgradeable,
    ReentrancyGuardUpgradeable,
    UUPSUpgradeable
{
    // ========== ROLES ==========
    bytes32 public constant CALCULATOR_ROLE = keccak256("CALCULATOR_ROLE");
    bytes32 public constant RISK_OFFICER_ROLE = keccak256("RISK_OFFICER_ROLE");
    bytes32 public constant PRICING_ORACLE_ROLE = keccak256("PRICING_ORACLE_ROLE");

    // ========== PRECISION CONSTANTS ==========
    uint256 public constant PRECISION = 1e18; // 18 decimal precision
    uint256 public constant PERCENT_PRECISION = 1e4; // 10000 = 100%
    uint256 public constant DAYS_IN_YEAR = 365;
    uint256 public constant SQRT_DAYS_IN_YEAR = 1911; // sqrt(365) * 100

    // ========== DIRECT LENDING STRUCTURES ==========
    struct DirectLendingParams {
        uint256 grossCollateralValue;    // GCV in USD
        uint256[] haircuts;              // Array of haircut %s (legal, liquidity, volatility, concentration)
        uint256 ltvRatio;               // Advance rate (40-70%)
        uint256 existingLiens;          // Existing debt
        uint256 baseRate;               // Base interest rate
        uint256 spread;                 // Credit spread
        uint256 annualCashFlow;         // Available cash flow
        uint256 minOverCollateral;      // Minimum OC target
    }

    struct DirectLendingResult {
        uint256 verifiedCollateralValue; // VCV
        uint256 borrowingBase;           // BB
        uint256 mintCapacity;            // Available debt capacity
        uint256 dscr;                    // Debt Service Coverage Ratio
        uint256 currentOC;               // Current over-collateralization
        uint256 priceDropTrigger;        // Price drop to hit OC target
    }

    // ========== REPO STRUCTURES ==========
    struct RepoAsset {
        uint256 price;                   // Current price
        uint256 quantity;                // Quantity held
        uint256 weight;                  // Weight in portfolio
        uint256 volatility;              // Annualized volatility (18 decimals)
    }

    struct RepoParams {
        RepoAsset[] assets;              // Bundle of assets (REC, carbon, water)
        uint256 tenorDays;               // Repo tenor in days
        uint256 varConfidence;           // VaR confidence (e.g., 233 for 99%)
        uint256 wrongWayRiskAddon;       // Wrong-way risk add-on
        uint256 haircutFloor;           // Minimum haircut
        uint256 riskFreeRate;           // Risk-free rate
        uint256 repoSpread;             // Repo spread
    }

    struct RepoResult {
        uint256 nav;                     // Net Asset Value
        uint256 bundleVolatility;        // Portfolio volatility
        uint256 varHaircut;             // VaR-based haircut
        uint256 totalHaircut;           // Total repo haircut
        uint256 cashRaised;             // Cash available
        uint256 annualCost;             // Annual interest cost
        uint256 marginCallAmount;       // Margin call under stress
    }

    // ========== SECURITIZATION STRUCTURES ==========
    struct SecuritizationParams {
        uint256 poolPV;                  // Pool present value
        uint256 overCollateralization;  // OC target %
        uint256 seniorShare;            // Senior tranche share %
        uint256 mezzShare;              // Mezz tranche share %
        uint256 assetYield;             // Weighted average coupon (assets)
        uint256 seniorCoupon;           // Senior coupon rate
        uint256 mezzCoupon;             // Mezz coupon rate
        uint256 feeRate;                // Management fee rate
        uint256 lossMean;               // Expected loss mean
        uint256 lossVolatility;         // Loss volatility
        uint256 stressZScore;           // Stress test z-score
    }

    struct SecuritizationResult {
        uint256 notesPar;               // Total notes par value
        uint256 seniorPar;              // Senior tranche par
        uint256 mezzPar;                // Mezz tranche par
        uint256 equityAmount;           // Equity/first loss
        uint256 excessSpread;           // Annual excess spread
        uint256 excessSpreadPercent;    // ES as % of pool
        uint256 seniorStressLoss;       // Senior loss under stress
        uint256 mezzStressLoss;         // Mezz loss under stress
        uint256 equityStressLoss;       // Equity loss under stress
        uint256 interestCoverage;       // Interest coverage ratio
        uint256 ocCushion;              // OC cushion %
    }

    // ========== STATE VARIABLES ==========
    mapping(address => mapping(bytes32 => DirectLendingResult)) public directLendingResults;
    mapping(address => mapping(bytes32 => RepoResult)) public repoResults;  
    mapping(address => mapping(bytes32 => SecuritizationResult)) public securitizationResults;

    // Risk parameters
    uint256 public maxLTV = 7000; // 70%
    uint256 public minDSCR = 1200; // 1.2x
    uint256 public maxVolatility = 5000; // 50%
    uint256 public minExcessSpread = 300; // 3%

    // ========== EVENTS ==========
    event DirectLendingCalculated(
        address indexed user,
        bytes32 indexed calculationId,
        uint256 mintCapacity,
        uint256 dscr,
        uint256 currentOC
    );

    event RepoCalculated(
        address indexed user,
        bytes32 indexed calculationId,
        uint256 cashRaised,
        uint256 totalHaircut,
        uint256 nav
    );

    event SecuritizationCalculated(
        address indexed user,
        bytes32 indexed calculationId,
        uint256 excessSpread,
        uint256 interestCoverage,
        uint256 ocCushion
    );

    // ========== INITIALIZER ==========
    function initialize(address admin) public initializer {
        __AccessControl_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();

        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(CALCULATOR_ROLE, admin);
        _grantRole(RISK_OFFICER_ROLE, admin);
    }

    // ========== DIRECT LENDING CALCULATIONS ==========
    
    /**
     * @dev Calculate direct lending metrics (stablecoins/CBDCs vs. rights)
     */
    function calculateDirectLending(
        DirectLendingParams memory params,
        bytes32 calculationId
    ) external onlyRole(CALCULATOR_ROLE) returns (DirectLendingResult memory result) {
        
        // 1. Calculate Verified Collateral Value (VCV)
        // VCV = GCV * ∏(1 - h_i)
        uint256 vcv = params.grossCollateralValue;
        for (uint256 i = 0; i < params.haircuts.length; i++) {
            vcv = (vcv * (PERCENT_PRECISION - params.haircuts[i])) / PERCENT_PRECISION;
        }
        result.verifiedCollateralValue = vcv;

        // 2. Calculate Borrowing Base (BB)
        // BB = VCV * LTV
        result.borrowingBase = (vcv * params.ltvRatio) / PERCENT_PRECISION;

        // 3. Calculate Mint Capacity
        // Debt = max(BB - L, 0)
        if (result.borrowingBase > params.existingLiens) {
            result.mintCapacity = result.borrowingBase - params.existingLiens;
        } else {
            result.mintCapacity = 0;
        }

        // 4. Calculate DSCR (Interest-only)
        // DSCR = CF / (Debt * r)
        uint256 totalRate = params.baseRate + params.spread;
        if (result.mintCapacity > 0 && totalRate > 0) {
            uint256 annualDebtService = (result.mintCapacity * totalRate) / PERCENT_PRECISION;
            result.dscr = (params.annualCashFlow * PRECISION) / annualDebtService;
        } else {
            result.dscr = type(uint256).max; // No debt service
        }

        // 5. Calculate Current Over-Collateralization
        // OC = (VCV - Debt) / Debt
        if (result.mintCapacity > 0) {
            result.currentOC = ((vcv - result.mintCapacity) * PRECISION) / result.mintCapacity;
        } else {
            result.currentOC = type(uint256).max;
        }

        // 6. Calculate Price Drop Trigger
        // Δ⁻_VCV = 1 - Debt(1 + OC_min) / VCV
        if (vcv > 0) {
            uint256 numerator = result.mintCapacity * (PRECISION + params.minOverCollateral);
            result.priceDropTrigger = PRECISION - (numerator / vcv);
        }

        // Store and emit
        directLendingResults[msg.sender][calculationId] = result;
        
        emit DirectLendingCalculated(
            msg.sender,
            calculationId,
            result.mintCapacity,
            result.dscr,
            result.currentOC
        );

        return result;
    }

    // ========== REPO CALCULATIONS ==========

    /**
     * @dev Calculate repo metrics for bundled assets (REC + carbon + water)
     */
    function calculateRepo(
        RepoParams memory params,
        bytes32 calculationId
    ) external onlyRole(CALCULATOR_ROLE) returns (RepoResult memory result) {
        
        // 1. Calculate NAV = Σ P_i * Q_i
        result.nav = 0;
        for (uint256 i = 0; i < params.assets.length; i++) {
            result.nav += params.assets[i].price * params.assets[i].quantity;
        }

        // 2. Calculate Bundle Volatility (no correlation assumption)
        // σ_b = √(Σ w_i² σ_i²)
        uint256 varianceSum = 0;
        for (uint256 i = 0; i < params.assets.length; i++) {
            uint256 weightedVol = (params.assets[i].weight * params.assets[i].volatility) / PERCENT_PRECISION;
            varianceSum += (weightedVol * weightedVol) / PRECISION;
        }
        result.bundleVolatility = _sqrt(varianceSum);

        // 3. Calculate VaR Haircut
        // H_VaR = z * σ_b * √(T/252)
        uint256 timeAdjustment = _sqrt((params.tenorDays * PRECISION) / 252);
        result.varHaircut = (params.varConfidence * result.bundleVolatility * timeAdjustment) 
                           / (100 * PRECISION);

        // 4. Calculate Total Repo Haircut
        // H_repo = max(H_VaR + a, H_0)
        uint256 totalHaircutCalc = result.varHaircut + params.wrongWayRiskAddon;
        result.totalHaircut = totalHaircutCalc > params.haircutFloor ? 
                              totalHaircutCalc : params.haircutFloor;

        // 5. Calculate Cash Raised
        // Cash = NAV * (1 - H_repo)
        result.cashRaised = (result.nav * (PERCENT_PRECISION - result.totalHaircut)) / PERCENT_PRECISION;

        // 6. Calculate Annual Cost
        // Cost = Cash * (r_f + spread)
        uint256 totalRepoRate = params.riskFreeRate + params.repoSpread;
        result.annualCost = (result.cashRaised * totalRepoRate) / PERCENT_PRECISION;

        // Store and emit
        repoResults[msg.sender][calculationId] = result;
        
        emit RepoCalculated(
            msg.sender,
            calculationId,
            result.cashRaised,
            result.totalHaircut,
            result.nav
        );

        return result;
    }

    // ========== SECURITIZATION CALCULATIONS ==========

    /**
     * @dev Calculate securitization metrics (ERC-3525/1400 tranches)
     */
    function calculateSecuritization(
        SecuritizationParams memory params,
        bytes32 calculationId
    ) external onlyRole(CALCULATOR_ROLE) returns (SecuritizationResult memory result) {
        
        // 1. Calculate Note Amounts
        // Notes% = 1 - OC
        uint256 notesPercent = PERCENT_PRECISION - params.overCollateralization;
        result.notesPar = (params.poolPV * notesPercent) / PERCENT_PRECISION;
        result.seniorPar = (result.notesPar * params.seniorShare) / PERCENT_PRECISION;
        result.mezzPar = (result.notesPar * params.mezzShare) / PERCENT_PRECISION;
        result.equityAmount = params.poolPV - result.notesPar;

        // 2. Calculate Excess Spread
        // ES = Pool*WAC - (Senior*c_S + Mezz*c_M) - Pool*fee
        uint256 assetIncome = (params.poolPV * params.assetYield) / PERCENT_PRECISION;
        uint256 seniorCost = (result.seniorPar * params.seniorCoupon) / PERCENT_PRECISION;
        uint256 mezzCost = (result.mezzPar * params.mezzCoupon) / PERCENT_PRECISION;
        uint256 fees = (params.poolPV * params.feeRate) / PERCENT_PRECISION;
        
        result.excessSpread = assetIncome - seniorCost - mezzCost - fees;
        result.excessSpreadPercent = (result.excessSpread * PERCENT_PRECISION) / params.poolPV;

        // 3. Calculate Interest Coverage
        // IC = Pool*WAC / (Senior*c_S + Mezz*c_M)
        uint256 totalCoupons = seniorCost + mezzCost;
        if (totalCoupons > 0) {
            result.interestCoverage = (assetIncome * PRECISION) / totalCoupons;
        } else {
            result.interestCoverage = type(uint256).max;
        }

        // 4. Calculate OC Cushion
        // OC cushion = Equity / Notes
        result.ocCushion = (result.equityAmount * PERCENT_PRECISION) / result.notesPar;

        // 5. Calculate Stress Losses
        // Stress loss = μ + z*σ
        uint256 stressLoss = params.lossMean + 
                            (params.stressZScore * params.lossVolatility) / 100;
        
        // Allocate losses (waterfall)
        uint256 stressLossAmount = (params.poolPV * stressLoss) / PERCENT_PRECISION;
        
        // Senior loss allocation
        uint256 seniorAttachment = (params.poolPV * params.overCollateralization) / PERCENT_PRECISION;
        if (stressLossAmount > seniorAttachment) {
            result.seniorStressLoss = _min(
                stressLossAmount - seniorAttachment,
                result.seniorPar
            );
        }

        // Mezz loss allocation  
        uint256 mezzAttachment = seniorAttachment + result.seniorPar;
        if (stressLossAmount > seniorAttachment) {
            uint256 mezzExposure = stressLossAmount > mezzAttachment ? 
                                  result.mezzPar : 
                                  stressLossAmount - seniorAttachment;
            result.mezzStressLoss = mezzExposure > result.seniorStressLoss ?
                                   mezzExposure - result.seniorStressLoss : 0;
        }

        // Equity loss allocation
        result.equityStressLoss = _min(stressLossAmount, result.equityAmount);

        // Store and emit
        securitizationResults[msg.sender][calculationId] = result;
        
        emit SecuritizationCalculated(
            msg.sender,
            calculationId,
            result.excessSpread,
            result.interestCoverage,
            result.ocCushion
        );

        return result;
    }

    // ========== UTILITY FUNCTIONS ==========

    function _sqrt(uint256 x) internal pure returns (uint256) {
        if (x == 0) return 0;
        uint256 z = (x + 1) / 2;
        uint256 y = x;
        while (z < y) {
            y = z;
            z = (x / z + z) / 2;
        }
        return y;
    }

    function _min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    function _max(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a : b;
    }

    // ========== ADMIN FUNCTIONS ==========

    function updateRiskParameters(
        uint256 _maxLTV,
        uint256 _minDSCR,
        uint256 _maxVolatility,
        uint256 _minExcessSpread
    ) external onlyRole(RISK_OFFICER_ROLE) {
        maxLTV = _maxLTV;
        minDSCR = _minDSCR;
        maxVolatility = _maxVolatility;
        minExcessSpread = _minExcessSpread;
    }

    function _authorizeUpgrade(address newImplementation) internal override onlyRole(DEFAULT_ADMIN_ROLE) {}
}