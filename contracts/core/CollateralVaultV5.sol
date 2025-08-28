// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @title CollateralVaultV5 - Advanced Collateral Management with Liquidation Engine
 * @notice Institutional-grade vault supporting CfD derivatives, margin calls, and liquidation
 * @dev Integrates with CfDEngine for automated margin management and liquidation workflows
 */
contract CollateralVaultV5 is 
    Initializable,
    AccessControlUpgradeable,
    ReentrancyGuardUpgradeable,
    PausableUpgradeable,
    UUPSUpgradeable
{
    using SafeERC20 for IERC20;

    // ========== ROLES ==========
    bytes32 public constant LIQUIDATOR_ROLE = keccak256("LIQUIDATOR_ROLE");
    bytes32 public constant AUTHORIZED_CALLER_ROLE = keccak256("AUTHORIZED_CALLER_ROLE");
    bytes32 public constant EMERGENCY_ROLE = keccak256("EMERGENCY_ROLE");
    bytes32 public constant ORACLE_ROLE = keccak256("ORACLE_ROLE");

    // ========== CONTRACTS ==========
    IERC20 public collateralToken;

    // ========== COLLATERAL STRUCTURES ==========
    struct UserCollateral {
        uint256 totalDeposited;     // Total ever deposited
        uint256 availableBalance;   // Available for withdrawal
        uint256 lockedBalance;      // Locked in positions/margin calls
        uint256 pendingWithdraw;    // Queued for withdrawal
        uint256 lastUpdate;        // Timestamp of last update
        bool emergencyExit;        // Emergency exit flag
    }

    struct LiquidationData {
        uint256 liquidationThreshold;    // Threshold for liquidation (basis points)
        uint256 liquidationPenalty;      // Penalty fee (basis points)
        uint256 gracePeriod;             // Grace period before liquidation
        bool isLiquidatable;             // Can be liquidated
        uint256 lastMarginCall;          // Timestamp of last margin call
        address assignedLiquidator;      // Assigned liquidator
    }

    struct VaultMetrics {
        uint256 totalCollateralLocked;
        uint256 totalAvailableCollateral;
        uint256 totalPendingWithdrawals;
        uint256 totalLiquidationPenalties;
        uint256 utilizationRatio;        // Locked / Total (basis points)
        uint256 lastMetricsUpdate;
    }

    // ========== STATE VARIABLES ==========
    mapping(address => UserCollateral) public userCollateral;
    mapping(address => LiquidationData) public liquidationSettings;
    mapping(address => mapping(address => uint256)) public authorizedAllocations; // user => caller => amount
    mapping(bytes32 => uint256) public positionCollateral; // positionId => locked amount

    VaultMetrics public vaultMetrics;
    
    // Global vault parameters
    uint256 public minimumCollateralRatio = 15000; // 150% in basis points
    uint256 public defaultLiquidationPenalty = 1000; // 10% in basis points
    uint256 public defaultGracePeriod = 24 hours;
    uint256 public emergencyWithdrawFee = 500; // 5% in basis points
    
    // Liquidation queue and batch processing
    address[] public liquidationQueue;
    mapping(address => bool) public inLiquidationQueue;
    uint256 public maxBatchSize = 50;

    // ========== EVENTS ==========
    event CollateralDeposited(address indexed user, uint256 amount, uint256 newBalance);
    event CollateralWithdrawn(address indexed user, uint256 amount, uint256 newBalance);
    event CollateralLocked(address indexed user, bytes32 indexed positionId, uint256 amount);
    event CollateralUnlocked(address indexed user, bytes32 indexed positionId, uint256 amount);
    event MarginCallIssued(address indexed user, uint256 requiredAmount, uint256 deadline);
    event LiquidationTriggered(address indexed user, address indexed liquidator, uint256 penaltyFee);
    event EmergencyExitActivated(address indexed user, uint256 penaltyFee);
    event VaultMetricsUpdated(uint256 utilization, uint256 totalLocked);

    // ========== ERRORS ==========
    error InsufficientCollateral();
    error CollateralLocked();
    error UnauthorizedCaller();
    error InvalidLiquidationThreshold();
    error GracePeriodNotExpired();
    error AlreadyInLiquidation();
    error InvalidBatchSize();
    error EmergencyExitActive();

    // ========== INITIALIZER ==========
    function initialize(
        address _collateralToken,
        address _complianceRegistry,
        address admin
    ) public initializer {
        __AccessControl_init();
        __ReentrancyGuard_init();
        __Pausable_init();
        __UUPSUpgradeable_init();

        collateralToken = IERC20(_collateralToken);
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(LIQUIDATOR_ROLE, admin);
        _grantRole(EMERGENCY_ROLE, admin);
        
        // Initialize vault metrics
        vaultMetrics = VaultMetrics({
            totalCollateralLocked: 0,
            totalAvailableCollateral: 0,
            totalPendingWithdrawals: 0,
            totalLiquidationPenalties: 0,
            utilizationRatio: 0,
            lastMetricsUpdate: block.timestamp
        });
    }

    // ========== COLLATERAL MANAGEMENT ==========
    
    function deposit(uint256 amount, address onBehalfOf) external nonReentrant whenNotPaused {
        require(amount > 0, "Cannot deposit zero");
        require(onBehalfOf != address(0), "Invalid beneficiary");
        
        // Transfer tokens from user
        collateralToken.safeTransferFrom(msg.sender, address(this), amount);
        
        // Update user collateral
        UserCollateral storage userCol = userCollateral[onBehalfOf];
        userCol.totalDeposited += amount;
        userCol.availableBalance += amount;
        userCol.lastUpdate = block.timestamp;
        
        // Update vault metrics
        vaultMetrics.totalAvailableCollateral += amount;
        _updateVaultMetrics();
        
        emit CollateralDeposited(onBehalfOf, amount, userCol.availableBalance);
    }
    
    function withdraw(uint256 amount, address to) external nonReentrant whenNotPaused {
        UserCollateral storage userCol = userCollateral[msg.sender];
        
        require(amount > 0, "Cannot withdraw zero");
        require(amount <= userCol.availableBalance, "Insufficient available balance");
        require(!userCol.emergencyExit, "Emergency exit active");
        
        // Update balances
        userCol.availableBalance -= amount;
        userCol.lastUpdate = block.timestamp;
        
        // Update vault metrics
        vaultMetrics.totalAvailableCollateral -= amount;
        _updateVaultMetrics();
        
        // Transfer tokens
        collateralToken.safeTransfer(to, amount);
        
        emit CollateralWithdrawn(msg.sender, amount, userCol.availableBalance);
    }
    
    function emergencyWithdraw(uint256 amount, address to) external nonReentrant {
        UserCollateral storage userCol = userCollateral[msg.sender];
        
        require(amount > 0, "Cannot withdraw zero");
        require(amount <= userCol.availableBalance, "Insufficient balance");
        
        // Calculate emergency fee
        uint256 fee = (amount * emergencyWithdrawFee) / 10000;
        uint256 withdrawAmount = amount - fee;
        
        // Update balances
        userCol.availableBalance -= amount;
        userCol.emergencyExit = true;
        userCol.lastUpdate = block.timestamp;
        
        // Update metrics
        vaultMetrics.totalAvailableCollateral -= amount;
        vaultMetrics.totalLiquidationPenalties += fee;
        _updateVaultMetrics();
        
        // Transfer tokens (minus fee)
        collateralToken.safeTransfer(to, withdrawAmount);
        
        emit EmergencyExitActivated(msg.sender, fee);
        emit CollateralWithdrawn(msg.sender, withdrawAmount, userCol.availableBalance);
    }

    // ========== POSITION COLLATERAL MANAGEMENT ==========
    
    function lockCollateral(
        address user,
        bytes32 positionId,
        uint256 amount
    ) external onlyRole(AUTHORIZED_CALLER_ROLE) nonReentrant {
        UserCollateral storage userCol = userCollateral[user];
        
        require(amount > 0, "Cannot lock zero");
        require(userCol.availableBalance >= amount, "Insufficient available collateral");
        
        // Update user balances
        userCol.availableBalance -= amount;
        userCol.lockedBalance += amount;
        userCol.lastUpdate = block.timestamp;
        
        // Track position collateral
        positionCollateral[positionId] = amount;
        
        // Update vault metrics
        vaultMetrics.totalAvailableCollateral -= amount;
        vaultMetrics.totalCollateralLocked += amount;
        _updateVaultMetrics();
        
        emit CollateralLocked(user, positionId, amount);
    }
    
    function unlockCollateral(
        address user,
        bytes32 positionId,
        uint256 amount
    ) external onlyRole(AUTHORIZED_CALLER_ROLE) nonReentrant {
        UserCollateral storage userCol = userCollateral[user];
        
        require(amount > 0, "Cannot unlock zero");
        require(userCol.lockedBalance >= amount, "Insufficient locked collateral");
        require(positionCollateral[positionId] >= amount, "Position has insufficient collateral");
        
        // Update user balances
        userCol.lockedBalance -= amount;
        userCol.availableBalance += amount;
        userCol.lastUpdate = block.timestamp;
        
        // Update position tracking
        positionCollateral[positionId] -= amount;
        
        // Update vault metrics
        vaultMetrics.totalCollateralLocked -= amount;
        vaultMetrics.totalAvailableCollateral += amount;
        _updateVaultMetrics();
        
        emit CollateralUnlocked(user, positionId, amount);
    }
    
    function reallocateCollateral(
        address user,
        bytes32 fromPosition,
        bytes32 toPosition,
        uint256 amount
    ) external onlyRole(AUTHORIZED_CALLER_ROLE) nonReentrant {
        require(amount > 0, "Cannot reallocate zero");
        require(positionCollateral[fromPosition] >= amount, "Insufficient source collateral");
        
        // Move collateral between positions
        positionCollateral[fromPosition] -= amount;
        positionCollateral[toPosition] += amount;
        
        userCollateral[user].lastUpdate = block.timestamp;
    }

    // ========== LIQUIDATION ENGINE ==========
    
    function initiateLiquidation(
        address user,
        uint256 requiredAmount,
        address assignedLiquidator
    ) external onlyRole(AUTHORIZED_CALLER_ROLE) nonReentrant {
        require(user != address(0), "Invalid user");
        require(requiredAmount > 0, "Invalid required amount");
        
        LiquidationData storage liqData = liquidationSettings[user];
        require(!liqData.isLiquidatable, "Already in liquidation");
        
        // Set liquidation parameters
        liqData.liquidationThreshold = requiredAmount;
        liqData.liquidationPenalty = defaultLiquidationPenalty;
        liqData.gracePeriod = defaultGracePeriod;
        liqData.isLiquidatable = true;
        liqData.lastMarginCall = block.timestamp;
        liqData.assignedLiquidator = assignedLiquidator;
        
        // Add to liquidation queue if not already there
        if (!inLiquidationQueue[user]) {
            liquidationQueue.push(user);
            inLiquidationQueue[user] = true;
        }
        
        emit MarginCallIssued(user, requiredAmount, block.timestamp + defaultGracePeriod);
    }
    
    function executeLiquidation(address user) external nonReentrant returns (uint256 penaltyFee) {
        LiquidationData storage liqData = liquidationSettings[user];
        UserCollateral storage userCol = userCollateral[user];
        
        require(liqData.isLiquidatable, "Not liquidatable");
        require(block.timestamp >= liqData.lastMarginCall + liqData.gracePeriod, "Grace period not expired");
        require(
            msg.sender == liqData.assignedLiquidator || hasRole(LIQUIDATOR_ROLE, msg.sender),
            "Unauthorized liquidator"
        );
        
        // Calculate penalty fee
        penaltyFee = (userCol.availableBalance * liqData.liquidationPenalty) / 10000;
        uint256 liquidationAmount = userCol.availableBalance - penaltyFee;
        
        // Update user collateral
        userCol.availableBalance = 0;
        userCol.emergencyExit = true;
        userCol.lastUpdate = block.timestamp;
        
        // Update liquidation state
        liqData.isLiquidatable = false;
        
        // Remove from liquidation queue
        _removeFromLiquidationQueue(user);
        
        // Update vault metrics
        vaultMetrics.totalAvailableCollateral -= (liquidationAmount + penaltyFee);
        vaultMetrics.totalLiquidationPenalties += penaltyFee;
        _updateVaultMetrics();
        
        // Transfer liquidation proceeds to liquidator
        if (liquidationAmount > 0) {
            collateralToken.safeTransfer(msg.sender, liquidationAmount);
        }
        
        emit LiquidationTriggered(user, msg.sender, penaltyFee);
        
        return penaltyFee;
    }
    
    function batchLiquidation(address[] memory users, uint256 maxGasUsed) 
        external 
        onlyRole(LIQUIDATOR_ROLE) 
        nonReentrant 
        returns (uint256 liquidationsExecuted) 
    {
        require(users.length <= maxBatchSize, "Batch size too large");
        
        uint256 gasStart = gasleft();
        liquidationsExecuted = 0;
        
        for (uint i = 0; i < users.length && gasleft() > maxGasUsed; i++) {
            address user = users[i];
            LiquidationData storage liqData = liquidationSettings[user];
            
            if (liqData.isLiquidatable && 
                block.timestamp >= liqData.lastMarginCall + liqData.gracePeriod) {
                try this.executeLiquidation(user) {
                    liquidationsExecuted++;
                } catch {
                    // Continue with next liquidation
                }
            }
        }
        
        return liquidationsExecuted;
    }
    
    function cancelLiquidation(address user) external onlyRole(AUTHORIZED_CALLER_ROLE) {
        LiquidationData storage liqData = liquidationSettings[user];
        require(liqData.isLiquidatable, "Not in liquidation");
        
        liqData.isLiquidatable = false;
        liqData.lastMarginCall = 0;
        liqData.assignedLiquidator = address(0);
        
        _removeFromLiquidationQueue(user);
    }

    // ========== VIEW FUNCTIONS ==========
    
    function getAvailableCollateral(address user) external view returns (uint256) {
        return userCollateral[user].availableBalance;
    }
    
    function getTotalCollateral(address user) external view returns (uint256) {
        UserCollateral memory userCol = userCollateral[user];
        return userCol.availableBalance + userCol.lockedBalance;
    }
    
    function getLockedCollateral(address user) external view returns (uint256) {
        return userCollateral[user].lockedBalance;
    }
    
    function getPositionCollateral(bytes32 positionId) external view returns (uint256) {
        return positionCollateral[positionId];
    }
    
    function isInLiquidation(address user) external view returns (bool) {
        return liquidationSettings[user].isLiquidatable;
    }
    
    function getLiquidationQueue() external view returns (address[] memory) {
        return liquidationQueue;
    }
    
    function getVaultUtilization() external view returns (uint256) {
        return vaultMetrics.utilizationRatio;
    }
    
    function totalCollateralLocked() external view returns (uint256) {
        return vaultMetrics.totalCollateralLocked;
    }
    
    function canBeeLiquidated(address user) external view returns (bool) {
        LiquidationData memory liqData = liquidationSettings[user];
        return liqData.isLiquidatable && 
               block.timestamp >= liqData.lastMarginCall + liqData.gracePeriod;
    }

    // ========== INTERNAL FUNCTIONS ==========
    
    function _updateVaultMetrics() internal {
        uint256 totalCollateral = vaultMetrics.totalAvailableCollateral + vaultMetrics.totalCollateralLocked;
        
        if (totalCollateral > 0) {
            vaultMetrics.utilizationRatio = (vaultMetrics.totalCollateralLocked * 10000) / totalCollateral;
        } else {
            vaultMetrics.utilizationRatio = 0;
        }
        
        vaultMetrics.lastMetricsUpdate = block.timestamp;
        
        emit VaultMetricsUpdated(vaultMetrics.utilizationRatio, vaultMetrics.totalCollateralLocked);
    }
    
    function _removeFromLiquidationQueue(address user) internal {
        if (!inLiquidationQueue[user]) return;
        
        for (uint i = 0; i < liquidationQueue.length; i++) {
            if (liquidationQueue[i] == user) {
                liquidationQueue[i] = liquidationQueue[liquidationQueue.length - 1];
                liquidationQueue.pop();
                inLiquidationQueue[user] = false;
                break;
            }
        }
    }

    // ========== ADMIN FUNCTIONS ==========
    
    function updateLiquidationParameters(
        uint256 _minimumCollateralRatio,
        uint256 _defaultLiquidationPenalty,
        uint256 _defaultGracePeriod
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(_minimumCollateralRatio >= 10000, "Ratio too low"); // Min 100%
        require(_defaultLiquidationPenalty <= 5000, "Penalty too high"); // Max 50%
        require(_defaultGracePeriod >= 1 hours && _defaultGracePeriod <= 7 days, "Invalid grace period");
        
        minimumCollateralRatio = _minimumCollateralRatio;
        defaultLiquidationPenalty = _defaultLiquidationPenalty;
        defaultGracePeriod = _defaultGracePeriod;
    }
    
    function setEmergencyWithdrawFee(uint256 _fee) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(_fee <= 2000, "Fee too high"); // Max 20%
        emergencyWithdrawFee = _fee;
    }
    
    function pause() external onlyRole(EMERGENCY_ROLE) {
        _pause();
    }
    
    function unpause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _unpause();
    }
    
    function emergencyRecovery(address token, uint256 amount, address to) 
        external 
        onlyRole(EMERGENCY_ROLE) 
    {
        require(to != address(0), "Invalid recipient");
        IERC20(token).safeTransfer(to, amount);
    }
    
    function _authorizeUpgrade(address newImplementation) internal override onlyRole(DEFAULT_ADMIN_ROLE) {}
}