// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";

/**
 * @title ComplianceRegistry - KYC/AML and Regulatory Compliance
 * @notice Manages user compliance levels for institutional trading
 */
contract ComplianceRegistry is 
    Initializable,
    AccessControlUpgradeable,
    UUPSUpgradeable
{
    bytes32 public constant COMPLIANCE_OFFICER_ROLE = keccak256("COMPLIANCE_OFFICER_ROLE");
    
    enum ComplianceLevel {
        NONE,           // 0 - No verification
        BASIC,          // 1 - Basic KYC
        ENHANCED,       // 2 - Enhanced due diligence
        INSTITUTIONAL   // 3 - Institutional grade
    }
    
    struct ComplianceData {
        ComplianceLevel level;
        uint256 lastUpdate;
        bool approved;
        bool sanctioned;
        bytes32 jurisdiction;
        uint256 approvalExpiry;
    }
    
    mapping(address => ComplianceData) public userCompliance;
    mapping(bytes32 => bool) public approvedJurisdictions;
    
    event UserApproved(address indexed user, ComplianceLevel level);
    event UserSanctioned(address indexed user);
    event JurisdictionApproved(bytes32 jurisdiction);
    
    function initialize(address admin) public initializer {
        __AccessControl_init();
        __UUPSUpgradeable_init();
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(COMPLIANCE_OFFICER_ROLE, admin);
        
        // Approve major jurisdictions
        approvedJurisdictions[keccak256("US")] = true;
        approvedJurisdictions[keccak256("EU")] = true;
        approvedJurisdictions[keccak256("UK")] = true;
        approvedJurisdictions[keccak256("CA")] = true;
        approvedJurisdictions[keccak256("AU")] = true;
    }
    
    function approveUser(address user, ComplianceLevel level) external onlyRole(COMPLIANCE_OFFICER_ROLE) {
        userCompliance[user] = ComplianceData({
            level: level,
            lastUpdate: block.timestamp,
            approved: true,
            sanctioned: false,
            jurisdiction: keccak256("US"),
            approvalExpiry: block.timestamp + 365 days
        });
        
        emit UserApproved(user, level);
    }
    
    function sanctionUser(address user) external onlyRole(COMPLIANCE_OFFICER_ROLE) {
        userCompliance[user].sanctioned = true;
        userCompliance[user].approved = false;
        userCompliance[user].lastUpdate = block.timestamp;
        
        emit UserSanctioned(user);
    }
    
    function isApproved(address user) external view returns (bool) {
        ComplianceData memory data = userCompliance[user];
        return data.approved && 
               !data.sanctioned && 
               block.timestamp < data.approvalExpiry &&
               data.level >= ComplianceLevel.BASIC;
    }
    
    function isSanctioned(address user) external view returns (bool) {
        return userCompliance[user].sanctioned;
    }
    
    function getKycLevel(address user) external view returns (ComplianceLevel) {
        return userCompliance[user].level;
    }
    
    function _authorizeUpgrade(address newImplementation) internal override onlyRole(DEFAULT_ADMIN_ROLE) {}
}