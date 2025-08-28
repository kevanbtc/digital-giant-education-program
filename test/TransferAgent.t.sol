// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "forge-std/Test.sol";
import "../contracts/rwa/TransferAgent.sol";
import "../contracts/ComplianceRegistry.sol";
import "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

contract TransferAgentTest is Test {
    TransferAgent public transferAgent;
    ComplianceRegistry public complianceRegistry;
    
    address public admin = address(0x1);
    address public registrar = address(0x2);
    address public complianceOfficer = address(0x3);
    address public holder1 = address(0x4);
    address public holder2 = address(0x5);
    address public operator = address(0x6);
    
    bytes32 public constant ORDINARY = keccak256("ordinary");
    bytes32 public constant PREFERRED_A = keccak256("preferred_a");
    bytes32 public constant RESTRICTED = keccak256("restricted");
    
    event PartitionCreated(bytes32 indexed partition, uint256 totalSupply, bytes metadata);
    event TransferByPartition(
        bytes32 indexed fromPartition,
        address indexed from,
        address indexed to,
        uint256 value,
        bytes data,
        bytes operatorData
    );
    event RegistrarUpdate(
        bytes32 indexed messageType,
        address indexed investor,
        bytes32 indexed partition,
        uint256 amount,
        bytes32 transactionId,
        bytes additionalData
    );

    function setUp() public {
        vm.startPrank(admin);
        
        // Deploy ComplianceRegistry
        ComplianceRegistry complianceImpl = new ComplianceRegistry();
        bytes memory complianceData = abi.encodeWithSelector(
            ComplianceRegistry.initialize.selector,
            admin
        );
        ERC1967Proxy complianceProxy = new ERC1967Proxy(address(complianceImpl), complianceData);
        complianceRegistry = ComplianceRegistry(address(complianceProxy));
        
        // Deploy TransferAgent
        TransferAgent transferAgentImpl = new TransferAgent();
        bytes memory transferAgentData = abi.encodeWithSelector(
            TransferAgent.initialize.selector,
            "Test Security Token",
            "TST",
            address(complianceRegistry),
            admin
        );
        ERC1967Proxy transferAgentProxy = new ERC1967Proxy(address(transferAgentImpl), transferAgentData);
        transferAgent = TransferAgent(address(transferAgentProxy));
        
        // Grant roles
        transferAgent.grantRole(transferAgent.REGISTRAR_ROLE(), registrar);
        transferAgent.grantRole(transferAgent.COMPLIANCE_OFFICER_ROLE(), complianceOfficer);
        
        // Approve test holders in compliance registry
        complianceRegistry.updateKycStatus(holder1, ComplianceRegistry.KycStatus.APPROVED, 0);
        complianceRegistry.updateKycStatus(holder2, ComplianceRegistry.KycStatus.APPROVED, 0);
        
        vm.stopPrank();
    }

    function testPartitionCreation() public {
        vm.startPrank(registrar);
        
        bytes memory metadata = abi.encode("Ordinary shares");
        
        vm.expectEmit(true, false, false, true);
        emit PartitionCreated(ORDINARY, 1000000, metadata);
        
        vm.expectEmit(true, true, true, false);
        emit RegistrarUpdate(
            "setr.010", // Subscription order
            address(transferAgent),
            ORDINARY,
            1000000,
            bytes32(0), // Will be computed
            metadata
        );
        
        transferAgent.createPartition(ORDINARY, 1000000, true, 0, metadata);
        
        // Verify partition was created
        (bytes32 name, uint256 totalSupply, bool transferable, uint256 lockUntil, bytes memory storedMetadata) = 
            transferAgent.partitions(ORDINARY);
        
        assertEq(name, ORDINARY);
        assertEq(totalSupply, 1000000);
        assertTrue(transferable);
        assertEq(lockUntil, 0);
        assertEq(storedMetadata, metadata);
        
        // Check total supply increased
        assertEq(transferAgent.totalSupply(), 1000000);
        
        vm.stopPrank();
    }

    function testPartitionTransfer() public {
        // Create partition first
        vm.prank(registrar);
        transferAgent.createPartition(ORDINARY, 1000000, true, 0, "");
        
        // Transfer tokens to holder1 (initial distribution)
        vm.prank(registrar);
        transferAgent.transferByPartition(ORDINARY, holder1, 100000, "Initial allocation");
        
        // Verify balance
        assertEq(transferAgent.balanceOfByPartition(ORDINARY, holder1), 100000);
        assertEq(transferAgent.balanceOf(holder1), 100000);
        
        // Transfer from holder1 to holder2
        vm.startPrank(holder1);
        
        vm.expectEmit(true, true, true, true);
        emit TransferByPartition(ORDINARY, holder1, holder2, 25000, "Transfer to holder2", "");
        
        transferAgent.transferByPartition(ORDINARY, holder2, 25000, "Transfer to holder2");
        
        vm.stopPrank();
        
        // Verify balances
        assertEq(transferAgent.balanceOfByPartition(ORDINARY, holder1), 75000);
        assertEq(transferAgent.balanceOfByPartition(ORDINARY, holder2), 25000);
        assertEq(transferAgent.balanceOf(holder1), 75000);
        assertEq(transferAgent.balanceOf(holder2), 25000);
        
        // Verify holder tracking
        bytes32[] memory holder1Partitions = transferAgent.partitionsOf(holder1);
        assertEq(holder1Partitions.length, 1);
        assertEq(holder1Partitions[0], ORDINARY);
        
        bytes32[] memory holder2Partitions = transferAgent.partitionsOf(holder2);
        assertEq(holder2Partitions.length, 1);
        assertEq(holder2Partitions[0], ORDINARY);
    }

    function testOperatorTransfer() public {
        // Setup
        vm.prank(registrar);
        transferAgent.createPartition(ORDINARY, 1000000, true, 0, "");
        vm.prank(registrar);
        transferAgent.transferByPartition(ORDINARY, holder1, 100000, "");
        
        // Authorize operator
        vm.prank(holder1);
        transferAgent.authorizeOperator(operator);
        
        assertTrue(transferAgent.isOperatorFor(operator, holder1));
        
        // Operator transfer
        vm.prank(operator);
        transferAgent.operatorTransferByPartition(
            ORDINARY,
            holder1,
            holder2,
            30000,
            "Operator transfer",
            "On behalf of holder1"
        );
        
        // Verify balances
        assertEq(transferAgent.balanceOfByPartition(ORDINARY, holder1), 70000);
        assertEq(transferAgent.balanceOfByPartition(ORDINARY, holder2), 30000);
    }

    function testTransferRestrictions() public {
        // Create non-transferable partition
        vm.prank(registrar);
        transferAgent.createPartition(RESTRICTED, 500000, false, 0, "Restricted shares");
        vm.prank(registrar);
        transferAgent.transferByPartition(RESTRICTED, holder1, 50000, "");
        
        // Try to transfer - should fail
        vm.prank(holder1);
        vm.expectRevert(TransferAgent.PartitionNotTransferable.selector);
        transferAgent.transferByPartition(RESTRICTED, holder2, 10000, "");
        
        // Enable transfers
        vm.prank(registrar);
        transferAgent.updatePartition(RESTRICTED, true, 0);
        
        // Now transfer should work
        vm.prank(holder1);
        transferAgent.transferByPartition(RESTRICTED, holder2, 10000, "Now allowed");
        
        assertEq(transferAgent.balanceOfByPartition(RESTRICTED, holder1), 40000);
        assertEq(transferAgent.balanceOfByPartition(RESTRICTED, holder2), 10000);
    }

    function testTimeLock() public {
        uint256 lockUntil = block.timestamp + 1 days;
        
        // Create time-locked partition
        vm.prank(registrar);
        transferAgent.createPartition(RESTRICTED, 500000, true, lockUntil, "Time locked");
        vm.prank(registrar);
        transferAgent.transferByPartition(RESTRICTED, holder1, 50000, "");
        
        // Try to transfer before unlock - should fail
        vm.prank(holder1);
        vm.expectRevert(TransferAgent.PartitionLocked.selector);
        transferAgent.transferByPartition(RESTRICTED, holder2, 10000, "");
        
        // Fast forward time
        vm.warp(lockUntil + 1);
        
        // Now transfer should work
        vm.prank(holder1);
        transferAgent.transferByPartition(RESTRICTED, holder2, 10000, "After unlock");
        
        assertEq(transferAgent.balanceOfByPartition(RESTRICTED, holder2), 10000);
    }

    function testMaxHoldingLimits() public {
        // Set max holding limit for holder2
        vm.prank(complianceOfficer);
        transferAgent.updateHolderRecord(holder2, false, 15000, "Max 15k tokens");
        
        // Setup
        vm.prank(registrar);
        transferAgent.createPartition(ORDINARY, 1000000, true, 0, "");
        vm.prank(registrar);
        transferAgent.transferByPartition(ORDINARY, holder1, 100000, "");
        
        // Transfer within limit should work
        vm.prank(holder1);
        transferAgent.transferByPartition(ORDINARY, holder2, 10000, "Within limit");
        
        // Transfer exceeding limit should fail
        vm.prank(holder1);
        vm.expectRevert(TransferAgent.MaxHoldingExceeded.selector);
        transferAgent.transferByPartition(ORDINARY, holder2, 10000, "Exceeds limit");
    }

    function testInsufficientBalance() public {
        // Setup
        vm.prank(registrar);
        transferAgent.createPartition(ORDINARY, 1000000, true, 0, "");
        vm.prank(registrar);
        transferAgent.transferByPartition(ORDINARY, holder1, 50000, "");
        
        // Try to transfer more than balance
        vm.prank(holder1);
        vm.expectRevert(TransferAgent.InsufficientPartitionBalance.selector);
        transferAgent.transferByPartition(ORDINARY, holder2, 60000, "Too much");
    }

    function testCorporateActionDividend() public {
        // Setup partition with holders
        vm.prank(registrar);
        transferAgent.createPartition(ORDINARY, 1000000, true, 0, "");
        vm.prank(registrar);
        transferAgent.transferByPartition(ORDINARY, holder1, 100000, "");
        vm.prank(registrar);
        transferAgent.transferByPartition(ORDINARY, holder2, 50000, "");
        
        // Grant corporate actions role
        vm.prank(admin);
        transferAgent.grantRole(transferAgent.CORPORATE_ACTIONS_ROLE(), admin);
        
        // Schedule dividend
        bytes32[] memory targetPartitions = new bytes32[](1);
        targetPartitions[0] = ORDINARY;
        
        bytes memory parameters = abi.encode(uint256(100)); // 100 wei per token
        
        vm.prank(admin);
        uint256 actionId = transferAgent.scheduleCorporateAction(
            "dividend",
            targetPartitions,
            block.timestamp + 1 days,
            block.timestamp,
            parameters
        );
        
        // Fast forward and execute
        vm.warp(block.timestamp + 1 days + 1);
        
        vm.prank(admin);
        transferAgent.executeCorporateAction(actionId);
        
        // Check action was marked as executed
        (,,,,,, bool executed) = transferAgent.corporateActions(actionId);
        assertTrue(executed);
    }

    function testStockSplit() public {
        // Setup
        vm.prank(registrar);
        transferAgent.createPartition(ORDINARY, 1000000, true, 0, "");
        vm.prank(registrar);
        transferAgent.transferByPartition(ORDINARY, holder1, 100000, "");
        
        vm.prank(admin);
        transferAgent.grantRole(transferAgent.CORPORATE_ACTIONS_ROLE(), admin);
        
        // Schedule 2:1 split
        bytes32[] memory targetPartitions = new bytes32[](1);
        targetPartitions[0] = ORDINARY;
        
        bytes memory parameters = abi.encode(uint256(2)); // 2:1 split
        
        vm.prank(admin);
        uint256 actionId = transferAgent.scheduleCorporateAction(
            "split",
            targetPartitions,
            block.timestamp + 1 days,
            block.timestamp,
            parameters
        );
        
        // Execute split
        vm.warp(block.timestamp + 1 days + 1);
        vm.prank(admin);
        transferAgent.executeCorporateAction(actionId);
        
        // Verify balances doubled
        assertEq(transferAgent.balanceOfByPartition(ORDINARY, holder1), 200000);
        assertEq(transferAgent.totalSupplyByPartition(ORDINARY), 2000000);
    }

    function testComplianceIntegration() public {
        // Mark holder2 as sanctioned
        vm.prank(admin);
        complianceRegistry.updateSanctionsStatus(holder2, true);
        
        // Setup
        vm.prank(registrar);
        transferAgent.createPartition(ORDINARY, 1000000, true, 0, "");
        vm.prank(registrar);
        transferAgent.transferByPartition(ORDINARY, holder1, 100000, "");
        
        // Transfer to sanctioned address should fail
        vm.prank(holder1);
        vm.expectRevert(TransferAgent.ComplianceCheckFailed.selector);
        transferAgent.transferByPartition(ORDINARY, holder2, 10000, "To sanctioned");
        
        // Remove sanctions
        vm.prank(admin);
        complianceRegistry.updateSanctionsStatus(holder2, false);
        
        // Now transfer should work
        vm.prank(holder1);
        transferAgent.transferByPartition(ORDINARY, holder2, 10000, "Now allowed");
        
        assertEq(transferAgent.balanceOfByPartition(ORDINARY, holder2), 10000);
    }

    function testMultiplePartitions() public {
        // Create multiple partitions
        vm.startPrank(registrar);
        transferAgent.createPartition(ORDINARY, 1000000, true, 0, "Ordinary shares");
        transferAgent.createPartition(PREFERRED_A, 500000, true, 0, "Preferred A shares");
        transferAgent.createPartition(RESTRICTED, 250000, false, 0, "Restricted shares");
        
        // Distribute tokens
        transferAgent.transferByPartition(ORDINARY, holder1, 100000, "");
        transferAgent.transferByPartition(PREFERRED_A, holder1, 50000, "");
        transferAgent.transferByPartition(RESTRICTED, holder1, 25000, "");
        vm.stopPrank();
        
        // Check holder has all partitions
        bytes32[] memory partitions = transferAgent.partitionsOf(holder1);
        assertEq(partitions.length, 3);
        
        // Check individual balances
        assertEq(transferAgent.balanceOfByPartition(ORDINARY, holder1), 100000);
        assertEq(transferAgent.balanceOfByPartition(PREFERRED_A, holder1), 50000);
        assertEq(transferAgent.balanceOfByPartition(RESTRICTED, holder1), 25000);
        
        // Check total balance
        assertEq(transferAgent.balanceOf(holder1), 175000);
        
        // Check all partitions view
        bytes32[] memory allPartitions = transferAgent.getAllPartitions();
        assertEq(allPartitions.length, 3);
    }

    function testEmptyPositionCleanup() public {
        // Setup
        vm.prank(registrar);
        transferAgent.createPartition(ORDINARY, 1000000, true, 0, "");
        vm.prank(registrar);
        transferAgent.transferByPartition(ORDINARY, holder1, 100000, "");
        
        // Transfer all tokens away
        vm.prank(holder1);
        transferAgent.transferByPartition(ORDINARY, holder2, 100000, "Transfer all");
        
        // Verify holder1 has no partitions left
        bytes32[] memory partitions = transferAgent.partitionsOf(holder1);
        assertEq(partitions.length, 0);
        assertEq(transferAgent.balanceOf(holder1), 0);
        
        // Verify holder count decreased
        assertEq(transferAgent.getHolderCount(), 1); // Only holder2 remains
        assertEq(transferAgent.getPartitionHolderCount(ORDINARY), 1);
    }

    function testPauseFunction() public {
        // Setup
        vm.prank(registrar);
        transferAgent.createPartition(ORDINARY, 1000000, true, 0, "");
        vm.prank(registrar);
        transferAgent.transferByPartition(ORDINARY, holder1, 100000, "");
        
        // Pause contract
        vm.prank(admin);
        transferAgent.pause();
        
        // Transfer should fail when paused
        vm.prank(holder1);
        vm.expectRevert("Pausable: paused");
        transferAgent.transferByPartition(ORDINARY, holder2, 10000, "Should fail");
        
        // Unpause and retry
        vm.prank(admin);
        transferAgent.unpause();
        
        vm.prank(holder1);
        transferAgent.transferByPartition(ORDINARY, holder2, 10000, "Should work");
        
        assertEq(transferAgent.balanceOfByPartition(ORDINARY, holder2), 10000);
    }

    function testUnauthorizedOperator() public {
        // Setup
        vm.prank(registrar);
        transferAgent.createPartition(ORDINARY, 1000000, true, 0, "");
        vm.prank(registrar);
        transferAgent.transferByPartition(ORDINARY, holder1, 100000, "");
        
        // Try operator transfer without authorization
        vm.prank(operator);
        vm.expectRevert(TransferAgent.NotAuthorizedOperator.selector);
        transferAgent.operatorTransferByPartition(ORDINARY, holder1, holder2, 10000, "", "");
    }

    function testRevokeOperator() public {
        // Setup
        vm.prank(registrar);
        transferAgent.createPartition(ORDINARY, 1000000, true, 0, "");
        vm.prank(registrar);
        transferAgent.transferByPartition(ORDINARY, holder1, 100000, "");
        
        // Authorize and then revoke operator
        vm.startPrank(holder1);
        transferAgent.authorizeOperator(operator);
        assertTrue(transferAgent.isOperatorFor(operator, holder1));
        
        transferAgent.revokeOperator(operator);
        assertFalse(transferAgent.isOperatorFor(operator, holder1));
        vm.stopPrank();
        
        // Operator should no longer be able to transfer
        vm.prank(operator);
        vm.expectRevert(TransferAgent.NotAuthorizedOperator.selector);
        transferAgent.operatorTransferByPartition(ORDINARY, holder1, holder2, 10000, "", "");
    }
}