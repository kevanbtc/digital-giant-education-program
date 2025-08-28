// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "@openzeppelin/contracts-upgradeable/token/ERC1155/ERC1155Upgradeable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/security/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/security/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "../oracles/interfaces/IPriceOracle.sol";
import "../vault/CollateralVaultV5.sol";
import "../ComplianceRegistry.sol";

/**
 * @title CfDEngine - Contract for Difference Derivatives with Margin & Liquidation
 * @notice Institutional-grade energy derivatives platform for PJM, ERCOT, CAISO, EU markets
 * @dev ERC-1155 tokens represent CfD positions with automated margin calls and liquidation
 */
contract CfDEngine is 
    ERC1155Upgradeable,
    AccessControlUpgradeable,
    ReentrancyGuardUpgradeable,
    PausableUpgradeable,
    UUPSUpgradeable
{
    // ========== ROLES ==========
    bytes32 public constant ISSUER_ROLE = keccak256("ISSUER_ROLE");
    bytes32 public constant MARGIN_KEEPER_ROLE = keccak256("MARGIN_KEEPER_ROLE");
    bytes32 public constant LIQUIDATOR_ROLE = keccak256("LIQUIDATOR_ROLE");
    bytes32 public constant ORACLE_ROLE = keccak256("ORACLE_ROLE");

    // ========== ENUMS ==========
    enum CfDType {
        FIXED_FOR_FLOATING,  // Fixed price vs floating market price
        FLOATING_FOR_FIXED,  // Floating market price vs fixed price
        BASIS_SWAP,          // One floating rate vs another floating rate
        COLLAR              // Capped and floored floating rate
    }

    enum PositionStatus {
        ACTIVE,
        MARGIN_CALL,
        LIQUIDATING,
        SETTLED,
        EXPIRED
    }

    // ========== STRUCTS ==========
    struct CfDContract {
        uint256 tokenId;
        CfDType cfDType;
        bytes32 underlying;      // "PJM_DA", "ERCOT_RT", "CAISO_SP15", etc.
        uint256 strikePrice;     // Fixed price in wei (scaled by 1e18)
        uint256 notional;        // Contract size in MWh (scaled by 1e18)
        uint64 startDate;
        uint64 endDate;
        uint64 settlementFreq;   // Settlement frequency in seconds
        address longParty;       // Buyer of the CfD
        address shortParty;      // Seller of the CfD
        uint256 initialMargin;   // Initial margin requirement (wei)
        uint256 maintenanceMargin; // Maintenance margin requirement (wei)
        int256 mtmValue;         // Current mark-to-market value (wei)
        uint256 lastSettlement;  // Timestamp of last settlement
        PositionStatus status;
        bytes metadata;          // IPFS hash for contract docs
    }

    struct MarginAccount {
        uint256 initialDeposit;    // Initial margin deposited
        uint256 variationMargin;   // Variation margin (can be negative as int256)
        int256 unrealizedPnL;      // Unrealized profit/loss
        int256 realizedPnL;        // Realized profit/loss from settlements
        uint256 lastMarginCall;    // Timestamp of last margin call
        bool inMarginCall;         // Whether account is in margin call
    }

    // ========== STATE VARIABLES ==========
    IPriceOracle public priceOracle;
    CollateralVaultV5 public collateralVault;
    ComplianceRegistry public complianceRegistry;

    // CfD contract storage
    mapping(uint256 => CfDContract) public cfDContracts;
    uint256 public nextTokenId;

    // Margin accounts: tokenId => party => MarginAccount
    mapping(uint256 => mapping(address => MarginAccount)) public marginAccounts;

    // Position tracking
    mapping(address => uint256[]) public userPositions;
    mapping(bytes32 => uint256[]) public underlyingPositions; // underlying => tokenIds
    
    // Risk parameters
    uint256 public defaultInitialMarginBps = 1000;  // 10%
    uint256 public defaultMaintenanceMarginBps = 500; // 5%
    uint256 public liquidationThresholdBps = 300;   // 3%
    uint256 public maxNotionalPerUser = 100000 ether; // 100k MWh max per user
    uint256 public marginCallGracePeriod = 24 hours;

    // Settlement tracking
    mapping(uint256 => uint256) public lastPriceUpdate;
    mapping(bytes32 => uint256) public underlyingLastPrice;

    // ========== EVENTS ==========
    event CfDCreated(
        uint256 indexed tokenId,
        address indexed longParty,
        address indexed shortParty,
        bytes32 underlying,
        uint256 strikePrice,
        uint256 notional,
        uint64 startDate,
        uint64 endDate
    );
    
    event MarkToMarket(
        uint256 indexed tokenId,
        bytes32 indexed underlying,
        uint256 marketPrice,
        int256 longPnL,
        int256 shortPnL,
        uint256 timestamp
    );
    
    event MarginCall(
        uint256 indexed tokenId,
        address indexed party,
        uint256 marginRequired,
        uint256 marginAvailable,
        uint256 deficit
    );
    
    event VariationMarginPosted(
        uint256 indexed tokenId,
        address indexed party,
        uint256 amount,
        uint256 newMarginBalance
    );
    
    event Liquidation(
        uint256 indexed tokenId,
        address indexed liquidatedParty,
        address indexed liquidator,
        uint256 liquidationValue,
        uint256 penalty
    );
    
    event Settlement(
        uint256 indexed tokenId,
        int256 longSettlement,
        int256 shortSettlement,
        uint256 settlementDate
    );

    // ========== ERRORS ==========
    error InvalidCfDParameters();
    error InsufficientMargin();
    error MarginCallActive();
    error NotInMarginCall();
    error LiquidationThresholdNotReached();
    error ContractNotActive();
    error ContractExpired();
    error UnauthorizedParty();
    error PriceStale();
    error ExceedsMaxNotional();

    // ========== INITIALIZER ==========
    function initialize(
        string memory uri,
        address _priceOracle,
        address _collateralVault,
        address _complianceRegistry,
        address admin
    ) public initializer {
        __ERC1155_init(uri);
        __AccessControl_init();
        __ReentrancyGuard_init();
        __Pausable_init();
        __UUPSUpgradeable_init();

        priceOracle = IPriceOracle(_priceOracle);
        collateralVault = CollateralVaultV5(_collateralVault);
        complianceRegistry = ComplianceRegistry(_complianceRegistry);
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ISSUER_ROLE, admin);
        _grantRole(MARGIN_KEEPER_ROLE, admin);
        _grantRole(LIQUIDATOR_ROLE, admin);
        
        nextTokenId = 1;
    }

    // ========== CFD CREATION ==========
    function createCfD(
        CfDType cfDType,
        bytes32 underlying,
        uint256 strikePrice,
        uint256 notional,
        uint64 startDate,
        uint64 endDate,
        uint64 settlementFreq,
        address longParty,
        address shortParty,
        bytes memory metadata
    ) external onlyRole(ISSUER_ROLE) nonReentrant whenNotPaused returns (uint256) {
        // Validate parameters
        if (startDate >= endDate || startDate < block.timestamp) revert InvalidCfDParameters();
        if (notional == 0 || strikePrice == 0) revert InvalidCfDParameters();
        
        // Check compliance
        require(_checkCompliance(longParty) && _checkCompliance(shortParty), "Compliance check failed");
        
        // Check notional limits
        uint256 userNotional = _getUserTotalNotional(longParty);
        if (userNotional + notional > maxNotionalPerUser) revert ExceedsMaxNotional();
        
        userNotional = _getUserTotalNotional(shortParty);
        if (userNotional + notional > maxNotionalPerUser) revert ExceedsMaxNotional();

        uint256 tokenId = nextTokenId++;
        
        // Calculate margin requirements
        uint256 initialMargin = (notional * defaultInitialMarginBps) / 10000;
        uint256 maintenanceMargin = (notional * defaultMaintenanceMarginBps) / 10000;
        
        // Create contract
        cfDContracts[tokenId] = CfDContract({
            tokenId: tokenId,
            cfDType: cfDType,
            underlying: underlying,
            strikePrice: strikePrice,
            notional: notional,
            startDate: startDate,
            endDate: endDate,
            settlementFreq: settlementFreq,
            longParty: longParty,
            shortParty: shortParty,
            initialMargin: initialMargin,
            maintenanceMargin: maintenanceMargin,
            mtmValue: 0,
            lastSettlement: startDate,
            status: PositionStatus.ACTIVE,
            metadata: metadata
        });
        
        // Initialize margin accounts
        marginAccounts[tokenId][longParty] = MarginAccount({
            initialDeposit: initialMargin,
            variationMargin: 0,
            unrealizedPnL: 0,
            realizedPnL: 0,
            lastMarginCall: 0,
            inMarginCall: false
        });
        
        marginAccounts[tokenId][shortParty] = MarginAccount({
            initialDeposit: initialMargin,
            variationMargin: 0,
            unrealizedPnL: 0,
            realizedPnL: 0,
            lastMarginCall: 0,
            inMarginCall: false
        });
        
        // Mint position tokens
        _mint(longParty, tokenId, 1, ""); // Long position
        _mint(shortParty, tokenId, 1, ""); // Short position
        
        // Track positions
        userPositions[longParty].push(tokenId);
        userPositions[shortParty].push(tokenId);
        underlyingPositions[underlying].push(tokenId);
        
        // Require initial margin deposit
        _requireInitialMargin(tokenId, longParty, initialMargin);
        _requireInitialMargin(tokenId, shortParty, initialMargin);
        
        emit CfDCreated(tokenId, longParty, shortParty, underlying, strikePrice, notional, startDate, endDate);
        
        return tokenId;
    }

    // ========== MARK-TO-MARKET ==========
    function markToMarket(uint256 tokenId) external onlyRole(MARGIN_KEEPER_ROLE) {
        CfDContract storage cfd = cfDContracts[tokenId];
        if (cfd.status != PositionStatus.ACTIVE) revert ContractNotActive();
        
        // Get current market price
        (uint256 marketPrice, uint256 timestamp) = priceOracle.getPrice(cfd.underlying);
        if (timestamp < block.timestamp - 1 hours) revert PriceStale();
        
        // Calculate P&L
        int256 priceDiff = int256(marketPrice) - int256(cfd.strikePrice);
        int256 longPnL = (priceDiff * int256(cfd.notional)) / 1e18;
        int256 shortPnL = -longPnL;
        
        // Update margin accounts
        MarginAccount storage longAccount = marginAccounts[tokenId][cfd.longParty];
        MarginAccount storage shortAccount = marginAccounts[tokenId][cfd.shortParty];
        
        longAccount.unrealizedPnL = longPnL;
        shortAccount.unrealizedPnL = shortPnL;
        
        // Update contract MTM
        cfd.mtmValue = longPnL;
        lastPriceUpdate[tokenId] = timestamp;
        underlyingLastPrice[cfd.underlying] = marketPrice;
        
        emit MarkToMarket(tokenId, cfd.underlying, marketPrice, longPnL, shortPnL, timestamp);
        
        // Check for margin calls
        _checkMarginRequirement(tokenId, cfd.longParty);
        _checkMarginRequirement(tokenId, cfd.shortParty);
    }

    // ========== MARGIN MANAGEMENT ==========
    function _checkMarginRequirement(uint256 tokenId, address party) internal {
        CfDContract storage cfd = cfDContracts[tokenId];
        MarginAccount storage account = marginAccounts[tokenId][party];
        
        uint256 totalMargin = account.initialDeposit + account.variationMargin;
        int256 accountValue = int256(totalMargin) + account.unrealizedPnL;
        
        if (accountValue < int256(cfd.maintenanceMargin)) {
            uint256 marginDeficit = cfd.maintenanceMargin - uint256(accountValue);
            
            if (!account.inMarginCall) {
                account.inMarginCall = true;
                account.lastMarginCall = block.timestamp;
                cfd.status = PositionStatus.MARGIN_CALL;
                
                emit MarginCall(tokenId, party, cfd.maintenanceMargin, uint256(accountValue), marginDeficit);
            }
            
            // Check for liquidation threshold
            if (accountValue < int256((cfd.maintenanceMargin * liquidationThresholdBps) / 10000)) {
                cfd.status = PositionStatus.LIQUIDATING;
            }
        } else if (account.inMarginCall) {
            // Margin call satisfied
            account.inMarginCall = false;
            
            // Check if other party also satisfied
            address otherParty = (party == cfd.longParty) ? cfd.shortParty : cfd.longParty;
            if (!marginAccounts[tokenId][otherParty].inMarginCall) {
                cfd.status = PositionStatus.ACTIVE;
            }
        }
    }

    function postVariationMargin(uint256 tokenId, uint256 amount) 
        external 
        nonReentrant 
        whenNotPaused 
    {
        CfDContract storage cfd = cfDContracts[tokenId];
        require(msg.sender == cfd.longParty || msg.sender == cfd.shortParty, "Not a party to contract");
        
        MarginAccount storage account = marginAccounts[tokenId][msg.sender];
        
        // Transfer margin from vault
        collateralVault.transferFrom(msg.sender, address(this), amount);
        
        account.variationMargin += amount;
        
        emit VariationMarginPosted(tokenId, msg.sender, amount, account.initialDeposit + account.variationMargin);
        
        // Recheck margin requirements
        _checkMarginRequirement(tokenId, msg.sender);
    }

    // ========== LIQUIDATION ==========
    function liquidatePosition(uint256 tokenId, address partyToLiquidate) 
        external 
        onlyRole(LIQUIDATOR_ROLE) 
        nonReentrant 
    {
        CfDContract storage cfd = cfDContracts[tokenId];
        if (cfd.status != PositionStatus.LIQUIDATING) revert LiquidationThresholdNotReached();
        
        MarginAccount storage account = marginAccounts[tokenId][partyToLiquidate];
        if (!account.inMarginCall) revert NotInMarginCall();
        
        // Check grace period
        if (block.timestamp < account.lastMarginCall + marginCallGracePeriod) {
            revert("Grace period not expired");
        }
        
        // Calculate liquidation value
        uint256 totalMargin = account.initialDeposit + account.variationMargin;
        int256 accountValue = int256(totalMargin) + account.unrealizedPnL;
        
        require(accountValue < int256(cfd.maintenanceMargin), "Above maintenance margin");
        
        // Liquidation penalty (10% of notional)
        uint256 penalty = (cfd.notional * 1000) / 10000;
        
        // Settle the position
        _forceSettle(tokenId, partyToLiquidate);
        
        // Transfer remaining margin to counterparty
        address counterParty = (partyToLiquidate == cfd.longParty) ? cfd.shortParty : cfd.longParty;
        
        if (accountValue > 0) {
            uint256 remainingMargin = uint256(accountValue);
            if (remainingMargin > penalty) {
                collateralVault.transfer(counterParty, remainingMargin - penalty);
            }
        }
        
        // Burn liquidated party's tokens
        _burn(partyToLiquidate, tokenId, balanceOf(partyToLiquidate, tokenId));
        
        cfd.status = PositionStatus.SETTLED;
        
        emit Liquidation(tokenId, partyToLiquidate, msg.sender, uint256(accountValue), penalty);
    }

    // ========== SETTLEMENT ==========
    function settle(uint256 tokenId) external nonReentrant {
        CfDContract storage cfd = cfDContracts[tokenId];
        require(msg.sender == cfd.longParty || msg.sender == cfd.shortParty, "Not a party");
        require(block.timestamp >= cfd.lastSettlement + cfd.settlementFreq, "Too early to settle");
        
        if (block.timestamp >= cfd.endDate) {
            _finalSettle(tokenId);
        } else {
            _periodicSettle(tokenId);
        }
    }

    function _periodicSettle(uint256 tokenId) internal {
        CfDContract storage cfd = cfDContracts[tokenId];
        
        // Get average price for settlement period
        (uint256 avgPrice,) = priceOracle.getAveragePrice(
            cfd.underlying, 
            cfd.lastSettlement, 
            block.timestamp
        );
        
        // Calculate settlement amounts
        int256 priceDiff = int256(avgPrice) - int256(cfd.strikePrice);
        int256 longSettlement = (priceDiff * int256(cfd.notional)) / 1e18;
        int256 shortSettlement = -longSettlement;
        
        // Update realized P&L
        MarginAccount storage longAccount = marginAccounts[tokenId][cfd.longParty];
        MarginAccount storage shortAccount = marginAccounts[tokenId][cfd.shortParty];
        
        longAccount.realizedPnL += longSettlement;
        shortAccount.realizedPnL += shortSettlement;
        
        // Transfer settlement amounts
        if (longSettlement > 0) {
            collateralVault.transfer(cfd.longParty, uint256(longSettlement));
            // Short party pays, deduct from their margin
            if (shortAccount.variationMargin >= uint256(-shortSettlement)) {
                shortAccount.variationMargin -= uint256(-shortSettlement);
            }
        } else if (longSettlement < 0) {
            collateralVault.transfer(cfd.shortParty, uint256(-longSettlement));
            // Long party pays, deduct from their margin
            if (longAccount.variationMargin >= uint256(longSettlement)) {
                longAccount.variationMargin -= uint256(longSettlement);
            }
        }
        
        cfd.lastSettlement = block.timestamp;
        
        emit Settlement(tokenId, longSettlement, shortSettlement, block.timestamp);
    }

    function _finalSettle(uint256 tokenId) internal {
        _periodicSettle(tokenId);
        
        CfDContract storage cfd = cfDContracts[tokenId];
        cfd.status = PositionStatus.SETTLED;
        
        // Return remaining margins
        _returnRemainingMargin(tokenId, cfd.longParty);
        _returnRemainingMargin(tokenId, cfd.shortParty);
        
        // Burn all tokens
        _burn(cfd.longParty, tokenId, balanceOf(cfd.longParty, tokenId));
        _burn(cfd.shortParty, tokenId, balanceOf(cfd.shortParty, tokenId));
    }

    function _forceSettle(uint256 tokenId, address liquidatedParty) internal {
        // Force settle without periodic settlement logic
        CfDContract storage cfd = cfDContracts[tokenId];
        MarginAccount storage account = marginAccounts[tokenId][liquidatedParty];
        
        // Realize the current unrealized P&L
        account.realizedPnL += account.unrealizedPnL;
        account.unrealizedPnL = 0;
    }

    function _returnRemainingMargin(uint256 tokenId, address party) internal {
        MarginAccount storage account = marginAccounts[tokenId][party];
        uint256 remainingMargin = account.initialDeposit + account.variationMargin;
        
        if (remainingMargin > 0) {
            collateralVault.transfer(party, remainingMargin);
            account.initialDeposit = 0;
            account.variationMargin = 0;
        }
    }

    // ========== VIEW FUNCTIONS ==========
    function getCfDContract(uint256 tokenId) external view returns (CfDContract memory) {
        return cfDContracts[tokenId];
    }

    function getMarginAccount(uint256 tokenId, address party) external view returns (MarginAccount memory) {
        return marginAccounts[tokenId][party];
    }

    function getUserPositions(address user) external view returns (uint256[] memory) {
        return userPositions[user];
    }

    function getUnderlyingPositions(bytes32 underlying) external view returns (uint256[] memory) {
        return underlyingPositions[underlying];
    }

    function calculateMarginRequirement(uint256 tokenId, address party) 
        external 
        view 
        returns (uint256 required, uint256 available, bool inMarginCall) 
    {
        CfDContract storage cfd = cfDContracts[tokenId];
        MarginAccount storage account = marginAccounts[tokenId][party];
        
        required = cfd.maintenanceMargin;
        available = account.initialDeposit + account.variationMargin;
        
        int256 accountValue = int256(available) + account.unrealizedPnL;
        inMarginCall = accountValue < int256(required);
    }

    function _getUserTotalNotional(address user) internal view returns (uint256) {
        uint256 totalNotional = 0;
        uint256[] memory positions = userPositions[user];
        
        for (uint256 i = 0; i < positions.length; i++) {
            CfDContract storage cfd = cfDContracts[positions[i]];
            if (cfd.status == PositionStatus.ACTIVE || cfd.status == PositionStatus.MARGIN_CALL) {
                totalNotional += cfd.notional;
            }
        }
        
        return totalNotional;
    }

    // ========== COMPLIANCE & UTILITY ==========
    function _checkCompliance(address party) internal view returns (bool) {
        if (address(complianceRegistry) == address(0)) return true;
        return complianceRegistry.isApproved(party) && !complianceRegistry.isSanctioned(party);
    }

    function _requireInitialMargin(uint256 tokenId, address party, uint256 amount) internal {
        // This would integrate with the CollateralVaultV5 to ensure margin is posted
        // For now, we assume the vault handles this validation
        require(collateralVault.balanceOf(party) >= amount, "Insufficient collateral");
    }

    // ========== ADMIN FUNCTIONS ==========
    function updateRiskParameters(
        uint256 _initialMarginBps,
        uint256 _maintenanceMarginBps,
        uint256 _liquidationThresholdBps,
        uint256 _maxNotionalPerUser,
        uint256 _marginCallGracePeriod
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        defaultInitialMarginBps = _initialMarginBps;
        defaultMaintenanceMarginBps = _maintenanceMarginBps;
        liquidationThresholdBps = _liquidationThresholdBps;
        maxNotionalPerUser = _maxNotionalPerUser;
        marginCallGracePeriod = _marginCallGracePeriod;
    }

    function updateOracle(address _priceOracle) external onlyRole(DEFAULT_ADMIN_ROLE) {
        priceOracle = IPriceOracle(_priceOracle);
    }

    function pause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _unpause();
    }

    function _beforeTokenTransfer(
        address operator,
        address from,
        address to,
        uint256[] memory ids,
        uint256[] memory amounts,
        bytes memory data
    ) internal override whenNotPaused {
        super._beforeTokenTransfer(operator, from, to, ids, amounts, data);
        
        // CfD positions are non-transferable except for liquidation
        if (from != address(0) && to != address(0)) {
            revert("CfD positions are non-transferable");
        }
    }

    function _authorizeUpgrade(address newImplementation) internal override onlyRole(DEFAULT_ADMIN_ROLE) {}

    function supportsInterface(bytes4 interfaceId) public view virtual override(ERC1155Upgradeable, AccessControlUpgradeable) returns (bool) {
        return super.supportsInterface(interfaceId);
    }
}