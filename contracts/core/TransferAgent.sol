// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "../ComplianceRegistry.sol";

/**
 * @title TransferAgent - Regulated Transfer Management
 * @notice Manages compliant transfers with KYC/AML checks
 */
contract TransferAgent is 
    Initializable,
    AccessControlUpgradeable,
    UUPSUpgradeable
{
    bytes32 public constant TRANSFER_AGENT_ROLE = keccak256("TRANSFER_AGENT_ROLE");
    
    ComplianceRegistry public complianceRegistry;
    
    mapping(address => bool) public authorizedTokens;
    mapping(address => mapping(address => bool)) public transferApprovals;
    
    event TransferAuthorized(address indexed from, address indexed to, uint256 amount);
    event TransferBlocked(address indexed from, address indexed to, uint256 amount, string reason);
    
    function initialize(address _complianceRegistry, address admin) public initializer {
        __AccessControl_init();
        __UUPSUpgradeable_init();
        
        complianceRegistry = ComplianceRegistry(_complianceRegistry);
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(TRANSFER_AGENT_ROLE, admin);
    }
    
    function authorizeTransfer(
        address from,
        address to,
        uint256 amount,
        address token
    ) external view returns (bool) {
        require(authorizedTokens[token], "Token not authorized");
        
        // Skip compliance checks for minting/burning
        if (from == address(0) || to == address(0)) {
            return true;
        }
        
        // Check compliance for both parties
        require(complianceRegistry.isApproved(from), "Sender not compliant");
        require(complianceRegistry.isApproved(to), "Recipient not compliant");
        require(!complianceRegistry.isSanctioned(from), "Sender sanctioned");
        require(!complianceRegistry.isSanctioned(to), "Recipient sanctioned");
        
        return true;
    }
    
    function authorizeToken(address token) external onlyRole(TRANSFER_AGENT_ROLE) {
        authorizedTokens[token] = true;
    }
    
    function _authorizeUpgrade(address newImplementation) internal override onlyRole(DEFAULT_ADMIN_ROLE) {}
}