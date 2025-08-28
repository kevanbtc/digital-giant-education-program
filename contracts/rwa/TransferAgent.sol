// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "@openzeppelin/contracts-upgradeable/token/ERC20/ERC20Upgradeable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/security/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/security/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "../ComplianceRegistry.sol";

/**
 * @title TransferAgent - ERC-1400 Compatible Transfer Agent & Registrar
 * @notice Manages cap table, transfer restrictions, and corporate actions for security tokens
 * @dev Implements partition-based holdings with compliance integration
 */
contract TransferAgent is 
    ERC20Upgradeable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    ReentrancyGuardUpgradeable,
    UUPSUpgradeable
{
    // ========== ROLES ==========
    bytes32 public constant REGISTRAR_ROLE = keccak256("REGISTRAR_ROLE");
    bytes32 public constant TRANSFER_AGENT_ROLE = keccak256("TRANSFER_AGENT_ROLE");
    bytes32 public constant CORPORATE_ACTIONS_ROLE = keccak256("CORPORATE_ACTIONS_ROLE");
    bytes32 public constant COMPLIANCE_OFFICER_ROLE = keccak256("COMPLIANCE_OFFICER_ROLE");

    // ========== PARTITION SYSTEM ==========
    struct Partition {
        bytes32 name;           // e.g., "ordinary", "preferred_a", "restricted"
        uint256 totalSupply;    // Total tokens in this partition
        bool transferable;      // Can tokens be transferred
        uint256 lockUntil;     // Timestamp until which partition is locked
        bytes metadata;        // Additional partition data (IPFS hash, etc.)
    }

    struct HolderRecord {
        mapping(bytes32 => uint256) partitionBalances;  // partition => balance
        bytes32[] partitions;                           // Array of partitions holder owns
        bool accredited;                               // Accredited investor status
        uint256 maxHolding;                           // Maximum tokens holder can own
        bytes metadata;                               // KYC/compliance metadata
    }

    // ========== STATE VARIABLES ==========
    ComplianceRegistry public complianceRegistry;
    
    // Partition management
    mapping(bytes32 => Partition) public partitions;
    bytes32[] public allPartitions;
    
    // Holder records
    mapping(address => HolderRecord) private holders;
    address[] public allHolders;
    
    // Transfer restrictions
    mapping(address => mapping(address => bool)) public authorizedOperators;
    mapping(bytes32 => uint256) public partitionMaxHolders;  // Max holders per partition
    mapping(bytes32 => uint256) public partitionCurrentHolders;
    
    // Corporate actions
    struct CorporateAction {
        uint256 id;
        bytes32 actionType;     // "dividend", "split", "redemption", "rights"
        bytes32[] targetPartitions;
        uint256 executionDate;
        uint256 recordDate;
        bytes parameters;       // Action-specific data
        bool executed;
    }
    
    mapping(uint256 => CorporateAction) public corporateActions;
    uint256 public nextActionId;

    // ========== EVENTS ==========
    event PartitionCreated(bytes32 indexed partition, uint256 totalSupply, bytes metadata);
    event PartitionUpdated(bytes32 indexed partition, bool transferable, uint256 lockUntil);
    event TransferByPartition(
        bytes32 indexed fromPartition,
        address indexed from,
        address indexed to,
        uint256 value,
        bytes data,
        bytes operatorData
    );
    event AuthorizedOperator(address indexed operator, address indexed holder);
    event RevokedOperator(address indexed operator, address indexed holder);
    event CorporateActionScheduled(
        uint256 indexed actionId,
        bytes32 indexed actionType,
        uint256 executionDate,
        bytes32[] targetPartitions
    );
    event CorporateActionExecuted(uint256 indexed actionId, bytes32 indexed actionType);
    
    // ISO 20022 mapped events
    event RegistrarUpdate(
        bytes32 indexed messageType,  // "setr.010" (subscription), "setr.012" (redemption)
        address indexed investor,
        bytes32 indexed partition,
        uint256 amount,
        bytes32 transactionId,
        bytes additionalData
    );

    // ========== ERRORS ==========
    error PartitionNotFound();
    error PartitionNotTransferable();
    error PartitionLocked();
    error InsufficientPartitionBalance();
    error MaxHoldersExceeded();
    error MaxHoldingExceeded();
    error NotAuthorizedOperator();
    error ComplianceCheckFailed();
    error CorporateActionNotFound();
    error CorporateActionAlreadyExecuted();

    // ========== INITIALIZER ==========
    function initialize(
        string memory name,
        string memory symbol,
        address _complianceRegistry,
        address admin
    ) public initializer {
        __ERC20_init(name, symbol);
        __AccessControl_init();
        __Pausable_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();

        complianceRegistry = ComplianceRegistry(_complianceRegistry);
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(REGISTRAR_ROLE, admin);
        _grantRole(TRANSFER_AGENT_ROLE, admin);
        
        nextActionId = 1;
    }

    // ========== PARTITION MANAGEMENT ==========
    function createPartition(
        bytes32 partition,
        uint256 initialSupply,
        bool transferable,
        uint256 lockUntil,
        bytes memory metadata
    ) external onlyRole(REGISTRAR_ROLE) {
        require(partitions[partition].name == bytes32(0), "Partition exists");
        
        partitions[partition] = Partition({
            name: partition,
            totalSupply: initialSupply,
            transferable: transferable,
            lockUntil: lockUntil,
            metadata: metadata
        });
        
        allPartitions.push(partition);
        _mint(address(this), initialSupply); // Mint to contract for distribution
        
        emit PartitionCreated(partition, initialSupply, metadata);
        emit RegistrarUpdate(
            "setr.010", // Subscription order
            address(this),
            partition,
            initialSupply,
            keccak256(abi.encode(partition, block.timestamp)),
            metadata
        );
    }

    function updatePartition(
        bytes32 partition,
        bool transferable,
        uint256 lockUntil
    ) external onlyRole(REGISTRAR_ROLE) {
        if (partitions[partition].name == bytes32(0)) revert PartitionNotFound();
        
        partitions[partition].transferable = transferable;
        partitions[partition].lockUntil = lockUntil;
        
        emit PartitionUpdated(partition, transferable, lockUntil);
    }

    // ========== PARTITION TRANSFERS ==========
    function transferByPartition(
        bytes32 partition,
        address to,
        uint256 value,
        bytes memory data
    ) external returns (bytes32) {
        return _transferByPartition(partition, msg.sender, to, value, data, "");
    }

    function operatorTransferByPartition(
        bytes32 partition,
        address from,
        address to,
        uint256 value,
        bytes memory data,
        bytes memory operatorData
    ) external returns (bytes32) {
        if (!authorizedOperators[from][msg.sender] && !hasRole(TRANSFER_AGENT_ROLE, msg.sender)) {
            revert NotAuthorizedOperator();
        }
        
        return _transferByPartition(partition, from, to, value, data, operatorData);
    }

    function _transferByPartition(
        bytes32 partition,
        address from,
        address to,
        uint256 value,
        bytes memory data,
        bytes memory operatorData
    ) internal returns (bytes32) {
        // Validate partition
        if (partitions[partition].name == bytes32(0)) revert PartitionNotFound();
        if (!partitions[partition].transferable) revert PartitionNotTransferable();
        if (block.timestamp < partitions[partition].lockUntil) revert PartitionLocked();
        
        // Check balances
        if (holders[from].partitionBalances[partition] < value) {
            revert InsufficientPartitionBalance();
        }
        
        // Compliance check
        if (!_checkTransferCompliance(from, to, value, partition)) {
            revert ComplianceCheckFailed();
        }
        
        // Update partition balances
        holders[from].partitionBalances[partition] -= value;
        holders[to].partitionBalances[partition] += value;
        
        // Update holder tracking
        if (holders[to].partitionBalances[partition] == value) {
            // New holder for this partition
            holders[to].partitions.push(partition);
            partitionCurrentHolders[partition]++;
            
            // Check max holders
            if (partitionMaxHolders[partition] > 0 && 
                partitionCurrentHolders[partition] > partitionMaxHolders[partition]) {
                revert MaxHoldersExceeded();
            }
            
            // Add to all holders if first partition
            if (holders[to].partitions.length == 1) {
                allHolders.push(to);
            }
        }
        
        // Check max holding limits
        if (holders[to].maxHolding > 0 && balanceOfByPartition(partition, to) > holders[to].maxHolding) {
            revert MaxHoldingExceeded();
        }
        
        // Clean up empty positions
        if (holders[from].partitionBalances[partition] == 0) {
            _removePartitionFromHolder(from, partition);
            partitionCurrentHolders[partition]--;
        }
        
        // Standard ERC-20 transfer for total balance tracking
        _transfer(from, to, value);
        
        emit TransferByPartition(partition, from, to, value, data, operatorData);
        emit RegistrarUpdate(
            "setr.011", // Transfer instruction
            to,
            partition,
            value,
            keccak256(abi.encode(from, to, partition, value, block.timestamp)),
            data
        );
        
        return partition;
    }

    function _checkTransferCompliance(
        address from,
        address to,
        uint256 value,
        bytes32 partition
    ) internal view returns (bool) {
        // Check compliance registry
        if (address(complianceRegistry) != address(0)) {
            if (!complianceRegistry.isApproved(to)) return false;
            if (complianceRegistry.isSanctioned(to)) return false;
        }
        
        // Additional partition-specific checks can be added here
        return true;
    }

    // ========== OPERATOR MANAGEMENT ==========
    function authorizeOperator(address operator) external {
        authorizedOperators[msg.sender][operator] = true;
        emit AuthorizedOperator(operator, msg.sender);
    }

    function revokeOperator(address operator) external {
        authorizedOperators[msg.sender][operator] = false;
        emit RevokedOperator(operator, msg.sender);
    }

    function isOperatorFor(address operator, address holder) external view returns (bool) {
        return authorizedOperators[holder][operator] || hasRole(TRANSFER_AGENT_ROLE, operator);
    }

    // ========== CORPORATE ACTIONS ==========
    function scheduleCorporateAction(
        bytes32 actionType,
        bytes32[] memory targetPartitions,
        uint256 executionDate,
        uint256 recordDate,
        bytes memory parameters
    ) external onlyRole(CORPORATE_ACTIONS_ROLE) returns (uint256) {
        uint256 actionId = nextActionId++;
        
        corporateActions[actionId] = CorporateAction({
            id: actionId,
            actionType: actionType,
            targetPartitions: targetPartitions,
            executionDate: executionDate,
            recordDate: recordDate,
            parameters: parameters,
            executed: false
        });
        
        emit CorporateActionScheduled(actionId, actionType, executionDate, targetPartitions);
        return actionId;
    }

    function executeCorporateAction(uint256 actionId) external onlyRole(CORPORATE_ACTIONS_ROLE) {
        CorporateAction storage action = corporateActions[actionId];
        
        if (action.id == 0) revert CorporateActionNotFound();
        if (action.executed) revert CorporateActionAlreadyExecuted();
        if (block.timestamp < action.executionDate) revert("Too early");
        
        // Execute action based on type
        if (action.actionType == "dividend") {
            _executeDividend(action);
        } else if (action.actionType == "split") {
            _executeStockSplit(action);
        } else if (action.actionType == "redemption") {
            _executeRedemption(action);
        }
        
        action.executed = true;
        emit CorporateActionExecuted(actionId, action.actionType);
    }

    function _executeDividend(CorporateAction memory action) internal {
        // Dividend distribution logic
        (uint256 dividendPerToken) = abi.decode(action.parameters, (uint256));
        
        for (uint256 i = 0; i < action.targetPartitions.length; i++) {
            bytes32 partition = action.targetPartitions[i];
            // Distribute dividends to all holders of this partition
            // Implementation depends on dividend token/method
        }
    }

    function _executeStockSplit(CorporateAction memory action) internal {
        // Stock split logic
        (uint256 splitRatio) = abi.decode(action.parameters, (uint256));
        
        for (uint256 i = 0; i < action.targetPartitions.length; i++) {
            bytes32 partition = action.targetPartitions[i];
            partitions[partition].totalSupply *= splitRatio;
            
            // Update all holder balances
            for (uint256 j = 0; j < allHolders.length; j++) {
                address holder = allHolders[j];
                if (holders[holder].partitionBalances[partition] > 0) {
                    holders[holder].partitionBalances[partition] *= splitRatio;
                }
            }
        }
    }

    function _executeRedemption(CorporateAction memory action) internal {
        // Redemption logic
        (uint256 redemptionPrice) = abi.decode(action.parameters, (uint256));
        
        for (uint256 i = 0; i < action.targetPartitions.length; i++) {
            bytes32 partition = action.targetPartitions[i];
            
            // Force redemption of all tokens in partition
            for (uint256 j = 0; j < allHolders.length; j++) {
                address holder = allHolders[j];
                uint256 balance = holders[holder].partitionBalances[partition];
                
                if (balance > 0) {
                    holders[holder].partitionBalances[partition] = 0;
                    _removePartitionFromHolder(holder, partition);
                    
                    // Transfer redemption payment (implementation depends on payment method)
                    emit TransferByPartition(partition, holder, address(0), balance, "", "");
                }
            }
            
            partitions[partition].totalSupply = 0;
        }
    }

    // ========== VIEW FUNCTIONS ==========
    function balanceOfByPartition(bytes32 partition, address holder) public view returns (uint256) {
        return holders[holder].partitionBalances[partition];
    }

    function partitionsOf(address holder) external view returns (bytes32[] memory) {
        return holders[holder].partitions;
    }

    function totalSupplyByPartition(bytes32 partition) external view returns (uint256) {
        return partitions[partition].totalSupply;
    }

    function getHolderRecord(address holder) external view returns (
        bytes32[] memory partitions,
        bool accredited,
        uint256 maxHolding,
        bytes memory metadata
    ) {
        HolderRecord storage record = holders[holder];
        return (record.partitions, record.accredited, record.maxHolding, record.metadata);
    }

    function getAllPartitions() external view returns (bytes32[] memory) {
        return allPartitions;
    }

    function getHolderCount() external view returns (uint256) {
        return allHolders.length;
    }

    function getPartitionHolderCount(bytes32 partition) external view returns (uint256) {
        return partitionCurrentHolders[partition];
    }

    // ========== ADMIN FUNCTIONS ==========
    function updateHolderRecord(
        address holder,
        bool accredited,
        uint256 maxHolding,
        bytes memory metadata
    ) external onlyRole(COMPLIANCE_OFFICER_ROLE) {
        holders[holder].accredited = accredited;
        holders[holder].maxHolding = maxHolding;
        holders[holder].metadata = metadata;
    }

    function setPartitionMaxHolders(
        bytes32 partition,
        uint256 maxHolders
    ) external onlyRole(REGISTRAR_ROLE) {
        partitionMaxHolders[partition] = maxHolders;
    }

    function updateComplianceRegistry(address _complianceRegistry) external onlyRole(DEFAULT_ADMIN_ROLE) {
        complianceRegistry = ComplianceRegistry(_complianceRegistry);
    }

    function pause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _unpause();
    }

    // ========== INTERNAL HELPERS ==========
    function _removePartitionFromHolder(address holder, bytes32 partition) internal {
        bytes32[] storage holderPartitions = holders[holder].partitions;
        
        for (uint256 i = 0; i < holderPartitions.length; i++) {
            if (holderPartitions[i] == partition) {
                holderPartitions[i] = holderPartitions[holderPartitions.length - 1];
                holderPartitions.pop();
                break;
            }
        }
        
        // If holder has no more partitions, remove from allHolders
        if (holderPartitions.length == 0) {
            for (uint256 i = 0; i < allHolders.length; i++) {
                if (allHolders[i] == holder) {
                    allHolders[i] = allHolders[allHolders.length - 1];
                    allHolders.pop();
                    break;
                }
            }
        }
    }

    function _beforeTokenTransfer(
        address from,
        address to,
        uint256 amount
    ) internal override whenNotPaused {
        super._beforeTokenTransfer(from, to, amount);
    }

    function _authorizeUpgrade(address newImplementation) internal override onlyRole(DEFAULT_ADMIN_ROLE) {}

    // ========== ERC-165 ==========
    function supportsInterface(bytes4 interfaceId) public view virtual override returns (bool) {
        return super.supportsInterface(interfaceId);
    }
}