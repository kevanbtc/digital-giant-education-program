// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title HydroValuations - Chainlink Oracle Consumer for Water Rights Pricing
/// @notice Real-time valuation feed for water rights domains
contract HydroValuations is Ownable, ReentrancyGuard {
    
    struct ValuationData {
        int256 usdValue;        // USD value in wei (18 decimals)
        uint256 timestamp;      // Last update timestamp
        uint256 confidence;     // Confidence score (0-100)
        bytes32 sourceHash;     // Hash of data sources used
    }
    
    struct PriceSource {
        string name;            // Source identifier
        uint256 weight;         // Weight in median calculation (basis points)
        bool isActive;          // Source status
        uint256 lastUpdate;     // Last successful update
    }
    
    // Core storage
    mapping(bytes32 => ValuationData) public valuations;
    mapping(address => bool) public authorizedOracles;
    mapping(string => PriceSource) public priceSources;
    
    // Configuration
    uint256 public constant STALENESS_THRESHOLD = 1 hours;
    uint256 public constant MIN_CONFIDENCE = 70; // Minimum 70% confidence
    uint256 public constant MAX_DEVIATION = 2000; // Max 20% deviation from median
    uint256 public constant HEARTBEAT_INTERVAL = 300; // 5 minutes
    
    // Circuit breaker
    bool public emergencyPaused;
    uint256 public pausedUntil;
    
    // Events
    event ValuationUpdated(
        bytes32 indexed namehash,
        int256 usdValue,
        uint256 confidence,
        uint256 timestamp
    );
    event OracleAuthorized(address indexed oracle, bool authorized);
    event SourceConfigured(string indexed source, uint256 weight, bool active);
    event CircuitBreakerTriggered(string reason, uint256 pausedUntil);
    event EmergencyPaused(bool paused);
    event StalenessAlert(bytes32 indexed namehash, uint256 lastUpdate);
    
    modifier onlyOracle() {
        require(authorizedOracles[msg.sender], "Not authorized oracle");
        _;
    }
    
    modifier notPaused() {
        require(!emergencyPaused, "Emergency paused");
        require(block.timestamp > pausedUntil, "Circuit breaker active");
        _;
    }
    
    constructor(address initialOwner) Ownable(initialOwner) {
        _initializePriceSources();
    }
    
    function _initializePriceSources() internal {
        // Configure initial price sources with weights
        priceSources["comparable_sales"] = PriceSource("comparable_sales", 4000, true, 0); // 40%
        priceSources["dcf_model"] = PriceSource("dcf_model", 3000, true, 0);              // 30%
        priceSources["replacement_cost"] = PriceSource("replacement_cost", 2000, true, 0); // 20%
        priceSources["market_demand"] = PriceSource("market_demand", 1000, true, 0);       // 10%
    }
    
    /// @notice Update valuation for a domain
    /// @param namehash Keccak256 hash of domain name
    /// @param usdValue USD value in wei (18 decimals)
    /// @param confidence Confidence score (0-100)
    /// @param sourceHash Hash of data sources used
    function updateValuation(
        bytes32 namehash,
        int256 usdValue,
        uint256 confidence,
        bytes32 sourceHash
    ) external onlyOracle notPaused nonReentrant {
        require(usdValue > 0, "Invalid price");
        require(confidence >= MIN_CONFIDENCE, "Confidence too low");
        
        ValuationData storage data = valuations[namehash];
        
        // Check for anomalous price deviation
        if (data.timestamp > 0) {
            uint256 deviation = _calculateDeviation(data.usdValue, usdValue);
            if (deviation > MAX_DEVIATION) {
                _triggerCircuitBreaker("Price deviation too high", 1 hours);
                return;
            }
        }
        
        data.usdValue = usdValue;
        data.timestamp = block.timestamp;
        data.confidence = confidence;
        data.sourceHash = sourceHash;
        
        emit ValuationUpdated(namehash, usdValue, confidence, block.timestamp);
    }
    
    /// @notice Batch update multiple valuations
    function batchUpdateValuations(
        bytes32[] calldata namehashes,
        int256[] calldata usdValues,
        uint256[] calldata confidences,
        bytes32[] calldata sourceHashes
    ) external onlyOracle notPaused nonReentrant {
        require(
            namehashes.length == usdValues.length &&
            usdValues.length == confidences.length &&
            confidences.length == sourceHashes.length,
            "Array length mismatch"
        );
        
        for (uint256 i = 0; i < namehashes.length; i++) {
            if (usdValues[i] > 0 && confidences[i] >= MIN_CONFIDENCE) {
                ValuationData storage data = valuations[namehashes[i]];
                data.usdValue = usdValues[i];
                data.timestamp = block.timestamp;
                data.confidence = confidences[i];
                data.sourceHash = sourceHashes[i];
                
                emit ValuationUpdated(namehashes[i], usdValues[i], confidences[i], block.timestamp);
            }
        }
    }
    
    /// @notice Get latest valuation for domain
    function getLatestPrice(bytes32 namehash) external view returns (int256, uint256) {
        ValuationData storage data = valuations[namehash];
        require(data.timestamp > 0, "No valuation data");
        
        if (_isDataStale(data.timestamp)) {
            revert("Valuation data stale");
        }
        
        return (data.usdValue, data.timestamp);
    }
    
    /// @notice Get full valuation data
    function getValuationData(bytes32 namehash) external view returns (ValuationData memory) {
        return valuations[namehash];
    }
    
    /// @notice Check if valuation data is stale
    function isValuationStale(bytes32 namehash) external view returns (bool) {
        ValuationData storage data = valuations[namehash];
        return _isDataStale(data.timestamp);
    }
    
    /// @notice Get multiple valuations in single call
    function getMultipleValuations(bytes32[] calldata namehashes) 
        external view returns (ValuationData[] memory) {
        ValuationData[] memory results = new ValuationData[](namehashes.length);
        
        for (uint256 i = 0; i < namehashes.length; i++) {
            results[i] = valuations[namehashes[i]];
        }
        
        return results;
    }
    
    /// @notice Calculate price with tier-based multipliers
    function getTieredPrice(bytes32 namehash, uint8 tier) external view returns (int256) {
        ValuationData storage data = valuations[namehash];
        require(data.timestamp > 0 && !_isDataStale(data.timestamp), "No valid valuation");
        
        // Tier multipliers (basis points)
        uint256[6] memory multipliers = [
            4000,   // Research: 0.4x
            10000,  // Distribution: 1.0x  
            20000,  // Treatment: 2.0x
            40000,  // Groundwater: 4.0x
            100000, // Surface: 10.0x
            200000  // Spring: 20.0x
        ];
        
        require(tier < 6, "Invalid tier");
        return (data.usdValue * int256(multipliers[tier])) / 10000;
    }
    
    /// @notice Emergency circuit breaker
    function triggerEmergencyPause() external onlyOwner {
        emergencyPaused = true;
        emit EmergencyPaused(true);
    }
    
    function resumeOperations() external onlyOwner {
        emergencyPaused = false;
        pausedUntil = 0;
        emit EmergencyPaused(false);
    }
    
    /// @notice Configure price source
    function configurePriceSource(
        string memory sourceName,
        uint256 weight,
        bool active
    ) external onlyOwner {
        require(weight <= 10000, "Weight too high");
        
        priceSources[sourceName] = PriceSource(sourceName, weight, active, 0);
        emit SourceConfigured(sourceName, weight, active);
    }
    
    /// @notice Authorize oracle address
    function setOracleAuthorization(address oracle, bool authorized) external onlyOwner {
        authorizedOracles[oracle] = authorized;
        emit OracleAuthorized(oracle, authorized);
    }
    
    /// @notice Heartbeat function for monitoring
    function heartbeat() external view returns (bool) {
        return !emergencyPaused && block.timestamp > pausedUntil;
    }
    
    /// @notice Get system status
    function getSystemStatus() external view returns (
        bool isHealthy,
        bool isPaused,
        uint256 pauseUntil,
        uint256 activeOracles
    ) {
        isHealthy = !emergencyPaused && block.timestamp > pausedUntil;
        isPaused = emergencyPaused;
        pauseUntil = pausedUntil;
        
        // Count active oracles (simplified)
        activeOracles = 0; // Would iterate through oracle addresses
    }
    
    // Internal functions
    function _triggerCircuitBreaker(string memory reason, uint256 duration) internal {
        pausedUntil = block.timestamp + duration;
        emit CircuitBreakerTriggered(reason, pausedUntil);
    }
    
    function _calculateDeviation(int256 oldPrice, int256 newPrice) internal pure returns (uint256) {
        if (oldPrice == 0) return 0;
        
        int256 diff = newPrice > oldPrice ? newPrice - oldPrice : oldPrice - newPrice;
        return (uint256(diff) * 10000) / uint256(oldPrice); // Return basis points
    }
    
    function _isDataStale(uint256 timestamp) internal view returns (bool) {
        return block.timestamp - timestamp > STALENESS_THRESHOLD;
    }
    
    /// @notice Check for stale data and emit alerts
    function checkStaleness(bytes32[] calldata namehashes) external {
        for (uint256 i = 0; i < namehashes.length; i++) {
            ValuationData storage data = valuations[namehashes[i]];
            if (data.timestamp > 0 && _isDataStale(data.timestamp)) {
                emit StalenessAlert(namehashes[i], data.timestamp);
            }
        }
    }
    
    /// @notice Emergency withdrawal
    function emergencyWithdraw() external onlyOwner {
        (bool success,) = owner().call{value: address(this).balance}("");
        require(success, "Withdrawal failed");
    }
}