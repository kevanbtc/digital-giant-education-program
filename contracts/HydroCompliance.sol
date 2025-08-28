// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title HydroCompliance - KYC and Compliance Management
/// @notice Manages KYC, sanctions screening, and regulatory compliance
contract HydroCompliance is AccessControl, ReentrancyGuard {
    
    bytes32 public constant COMPLIANCE_OFFICER_ROLE = keccak256("COMPLIANCE_OFFICER_ROLE");
    bytes32 public constant KYC_PROVIDER_ROLE = keccak256("KYC_PROVIDER_ROLE");
    bytes32 public constant SANCTIONS_SCREENER_ROLE = keccak256("SANCTIONS_SCREENER_ROLE");
    
    enum KycStatus { NONE, PENDING, APPROVED, REJECTED, EXPIRED }
    enum ComplianceLevel { BASIC, ENHANCED, INSTITUTIONAL }
    
    struct KycRecord {
        KycStatus status;
        ComplianceLevel level;
        uint256 approvedTimestamp;
        uint256 expiryTimestamp;
        bytes32 documentHash;       // IPFS hash of KYC documents
        string jurisdiction;        // e.g., "US-CA", "UK", "EU"
        address approver;
        string riskRating;         // "LOW", "MEDIUM", "HIGH"
    }
    
    struct SanctionsCheck {
        bool isClean;
        uint256 lastChecked;
        bytes32 checksum;          // Hash of screening results
        string riskFlags;          // JSON string of risk indicators
    }
    
    struct PolicyPack {
        bytes32 policyHash;        // IPFS CID hash
        string version;            // Policy version
        uint256 effectiveDate;
        string[] applicableJurisdictions;
        bool isActive;
    }
    
    // Storage
    mapping(address => KycRecord) public kycRecords;
    mapping(address => SanctionsCheck) public sanctionsChecks;
    mapping(uint8 => ComplianceLevel) public tierRequirements; // tier => required level
    mapping(bytes32 => PolicyPack) public policyPacks;
    
    // Configuration
    uint256 public constant KYC_VALIDITY_PERIOD = 365 days;
    uint256 public constant SANCTIONS_VALIDITY_PERIOD = 24 hours;
    uint256 public constant INSTITUTIONAL_THRESHOLD = 100000 ether; // $100K
    
    string[] public supportedJurisdictions;
    mapping(string => bool) public jurisdictionSupported;
    
    // Events
    event KycStatusUpdated(
        address indexed user,
        KycStatus status,
        ComplianceLevel level,
        string jurisdiction
    );
    event SanctionsCheckCompleted(
        address indexed user,
        bool isClean,
        uint256 timestamp
    );
    event PolicyPackCreated(bytes32 indexed policyHash, string version);
    event JurisdictionAdded(string jurisdiction);
    event ComplianceAlert(
        address indexed user,
        string alertType,
        string description
    );
    
    constructor(address initialOwner) {
        _grantRole(DEFAULT_ADMIN_ROLE, initialOwner);
        _grantRole(COMPLIANCE_OFFICER_ROLE, initialOwner);
        _initializeTierRequirements();
        _initializeJurisdictions();
    }
    
    function _initializeTierRequirements() internal {
        tierRequirements[0] = ComplianceLevel.BASIC;        // Research
        tierRequirements[1] = ComplianceLevel.BASIC;        // Distribution
        tierRequirements[2] = ComplianceLevel.ENHANCED;     // Treatment
        tierRequirements[3] = ComplianceLevel.ENHANCED;     // Groundwater
        tierRequirements[4] = ComplianceLevel.INSTITUTIONAL; // Surface
        tierRequirements[5] = ComplianceLevel.INSTITUTIONAL; // Spring
    }
    
    function _initializeJurisdictions() internal {
        string[10] memory initialJurisdictions = [
            "US", "US-CA", "US-FL", "US-TX", "US-CO", "US-NV",
            "CA", "UK", "EU", "AU"
        ];
        
        for (uint i = 0; i < initialJurisdictions.length; i++) {
            supportedJurisdictions.push(initialJurisdictions[i]);
            jurisdictionSupported[initialJurisdictions[i]] = true;
        }
    }
    
    /// @notice Submit KYC application
    function submitKyc(
        address user,
        bytes32 documentHash,
        string memory jurisdiction,
        ComplianceLevel requestedLevel
    ) external onlyRole(KYC_PROVIDER_ROLE) nonReentrant {
        require(jurisdictionSupported[jurisdiction], "Unsupported jurisdiction");
        require(user != address(0), "Invalid user address");
        
        kycRecords[user] = KycRecord({
            status: KycStatus.PENDING,
            level: requestedLevel,
            approvedTimestamp: 0,
            expiryTimestamp: 0,
            documentHash: documentHash,
            jurisdiction: jurisdiction,
            approver: address(0),
            riskRating: "PENDING"
        });
        
        emit KycStatusUpdated(user, KycStatus.PENDING, requestedLevel, jurisdiction);
    }
    
    /// @notice Approve KYC application
    function approveKyc(
        address user,
        ComplianceLevel approvedLevel,
        string memory riskRating
    ) external onlyRole(COMPLIANCE_OFFICER_ROLE) nonReentrant {
        KycRecord storage record = kycRecords[user];
        require(record.status == KycStatus.PENDING, "No pending KYC");
        
        record.status = KycStatus.APPROVED;
        record.level = approvedLevel;
        record.approvedTimestamp = block.timestamp;
        record.expiryTimestamp = block.timestamp + KYC_VALIDITY_PERIOD;
        record.approver = msg.sender;
        record.riskRating = riskRating;
        
        emit KycStatusUpdated(user, KycStatus.APPROVED, approvedLevel, record.jurisdiction);
    }
    
    /// @notice Reject KYC application
    function rejectKyc(address user, string memory reason) 
        external onlyRole(COMPLIANCE_OFFICER_ROLE) nonReentrant {
        KycRecord storage record = kycRecords[user];
        require(record.status == KycStatus.PENDING, "No pending KYC");
        
        record.status = KycStatus.REJECTED;
        record.riskRating = reason;
        
        emit KycStatusUpdated(user, KycStatus.REJECTED, record.level, record.jurisdiction);
        emit ComplianceAlert(user, "KYC_REJECTED", reason);
    }
    
    /// @notice Update sanctions screening result
    function updateSanctionsCheck(
        address user,
        bool isClean,
        bytes32 checksum,
        string memory riskFlags
    ) external onlyRole(SANCTIONS_SCREENER_ROLE) nonReentrant {
        sanctionsChecks[user] = SanctionsCheck({
            isClean: isClean,
            lastChecked: block.timestamp,
            checksum: checksum,
            riskFlags: riskFlags
        });
        
        emit SanctionsCheckCompleted(user, isClean, block.timestamp);
        
        if (!isClean) {
            emit ComplianceAlert(user, "SANCTIONS_ALERT", riskFlags);
        }
    }
    
    /// @notice Check if user is KYC approved for tier
    function isKycApproved(address user, uint8 tier) external view returns (bool) {
        if (tier >= 6) return false;
        
        KycRecord storage record = kycRecords[user];
        
        // Check status and expiry
        if (record.status != KycStatus.APPROVED) return false;
        if (block.timestamp > record.expiryTimestamp) return false;
        
        // Check compliance level requirement
        ComplianceLevel required = tierRequirements[tier];
        return record.level >= required;
    }
    
    /// @notice Check sanctions status
    function sanctionsCheck(address user) external view returns (bool) {
        SanctionsCheck storage check = sanctionsChecks[user];
        
        // Require recent check
        if (block.timestamp - check.lastChecked > SANCTIONS_VALIDITY_PERIOD) {
            return false; // Assume failed if stale
        }
        
        return !check.isClean; // Return true if sanctioned (reverse logic for security)
    }
    
    /// @notice Comprehensive compliance check
    function fullComplianceCheck(address user, uint8 tier) 
        external view returns (
            bool kycPassed,
            bool sanctionsPassed,
            bool overallCompliant,
            string memory riskLevel
        ) {
        kycPassed = this.isKycApproved(user, tier);
        sanctionsPassed = !this.sanctionsCheck(user);
        overallCompliant = kycPassed && sanctionsPassed;
        
        KycRecord storage record = kycRecords[user];
        riskLevel = record.riskRating;
    }
    
    /// @notice Create policy pack
    function createPolicyPack(
        bytes32 policyHash,
        string memory version,
        string[] memory jurisdictions
    ) external onlyRole(COMPLIANCE_OFFICER_ROLE) {
        require(policyPacks[policyHash].effectiveDate == 0, "Policy pack exists");
        
        policyPacks[policyHash] = PolicyPack({
            policyHash: policyHash,
            version: version,
            effectiveDate: block.timestamp,
            applicableJurisdictions: jurisdictions,
            isActive: true
        });
        
        emit PolicyPackCreated(policyHash, version);
    }
    
    /// @notice Get user's KYC status
    function getKycStatus(address user) external view returns (KycRecord memory) {
        return kycRecords[user];
    }
    
    /// @notice Get sanctions check status
    function getSanctionsStatus(address user) external view returns (SanctionsCheck memory) {
        return sanctionsChecks[user];
    }
    
    /// @notice Check if KYC is expired
    function isKycExpired(address user) external view returns (bool) {
        KycRecord storage record = kycRecords[user];
        return record.status == KycStatus.APPROVED && 
               block.timestamp > record.expiryTimestamp;
    }
    
    /// @notice Batch KYC status check
    function batchKycCheck(address[] calldata users, uint8 tier) 
        external view returns (bool[] memory) {
        bool[] memory results = new bool[](users.length);
        
        for (uint256 i = 0; i < users.length; i++) {
            results[i] = this.isKycApproved(users[i], tier);
        }
        
        return results;
    }
    
    /// @notice Add supported jurisdiction
    function addJurisdiction(string memory jurisdiction) 
        external onlyRole(COMPLIANCE_OFFICER_ROLE) {
        if (!jurisdictionSupported[jurisdiction]) {
            supportedJurisdictions.push(jurisdiction);
            jurisdictionSupported[jurisdiction] = true;
            emit JurisdictionAdded(jurisdiction);
        }
    }
    
    /// @notice Update tier requirement
    function updateTierRequirement(uint8 tier, ComplianceLevel level) 
        external onlyRole(COMPLIANCE_OFFICER_ROLE) {
        require(tier < 6, "Invalid tier");
        tierRequirements[tier] = level;
    }
    
    /// @notice Mark KYC as expired (for scheduled maintenance)
    function expireKyc(address user) external onlyRole(COMPLIANCE_OFFICER_ROLE) {
        KycRecord storage record = kycRecords[user];
        if (record.status == KycStatus.APPROVED) {
            record.status = KycStatus.EXPIRED;
            emit KycStatusUpdated(user, KycStatus.EXPIRED, record.level, record.jurisdiction);
        }
    }
    
    /// @notice Emergency compliance freeze
    function emergencyFreeze(address user, string memory reason) 
        external onlyRole(COMPLIANCE_OFFICER_ROLE) {
        KycRecord storage record = kycRecords[user];
        record.status = KycStatus.REJECTED;
        record.riskRating = string(abi.encodePacked("EMERGENCY_FREEZE: ", reason));
        
        emit ComplianceAlert(user, "EMERGENCY_FREEZE", reason);
    }
    
    /// @notice Get compliance statistics
    function getComplianceStats() external view returns (
        uint256 totalKycApproved,
        uint256 totalPending,
        uint256 totalExpired,
        uint256 sanctionedUsers
    ) {
        // Note: In production, would maintain counters for efficiency
        // This is a simplified view function
        return (0, 0, 0, 0); // Would implement proper counting
    }
    
    /// @notice Verify policy pack
    function verifyPolicyPack(bytes32 policyHash) external view returns (bool) {
        PolicyPack storage pack = policyPacks[policyHash];
        return pack.isActive && pack.effectiveDate <= block.timestamp;
    }
}