// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "forge-std/Test.sol";
import "../contracts/energy/CarbonAllowance1155.sol";
import "../contracts/ComplianceRegistry.sol";
import "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

contract CarbonAllowance1155Test is Test {
    CarbonAllowance1155 public carbon;
    ComplianceRegistry public compliance;
    
    address public admin = address(0x1);
    address public issuer = address(0x2);
    address public oracle = address(0x3);
    address public holder1 = address(0x4);
    address public holder2 = address(0x5);
    address public retiree = address(0x6);
    
    // Test registry types
    CarbonAllowance1155.CarbonRegistry constant EU_ETS = CarbonAllowance1155.CarbonRegistry.EU_ETS;
    CarbonAllowance1155.CarbonRegistry constant VERRA_VCS = CarbonAllowance1155.CarbonRegistry.VERRA_VCS;
    CarbonAllowance1155.CarbonRegistry constant CALIFORNIA_CAT = CarbonAllowance1155.CarbonRegistry.CALIFORNIA_CAT;
    
    CarbonAllowance1155.CreditType constant ALLOWANCE = CarbonAllowance1155.CreditType.ALLOWANCE;
    CarbonAllowance1155.CreditType constant OFFSET = CarbonAllowance1155.CreditType.OFFSET;
    
    event CarbonMinted(
        uint256 indexed tokenId,
        address indexed to,
        uint256 amount,
        CarbonAllowance1155.CarbonRegistry indexed registry,
        CarbonAllowance1155.CreditType creditType,
        uint16 vintage,
        bytes32 projectId
    );
    
    event CarbonRetired(
        uint256 indexed tokenId,
        address indexed retiree,
        uint256 amount,
        bytes32 indexed retirementId,
        string purpose,
        bytes certificateCID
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
        compliance = ComplianceRegistry(address(complianceProxy));
        
        // Deploy CarbonAllowance1155
        CarbonAllowance1155 carbonImpl = new CarbonAllowance1155();
        bytes memory carbonData = abi.encodeWithSelector(
            CarbonAllowance1155.initialize.selector,
            "https://carbon.example.com/{id}",
            address(compliance),
            admin
        );
        ERC1967Proxy carbonProxy = new ERC1967Proxy(address(carbonImpl), carbonData);
        carbon = CarbonAllowance1155(address(carbonProxy));
        
        // Grant roles
        carbon.grantRole(carbon.ISSUER_ROLE(), issuer);
        carbon.grantRole(carbon.ORACLE_ROLE(), oracle);
        
        // Approve test addresses in compliance
        compliance.updateKycStatus(holder1, ComplianceRegistry.KycStatus.APPROVED, 0);
        compliance.updateKycStatus(holder2, ComplianceRegistry.KycStatus.APPROVED, 0);
        compliance.updateKycStatus(retiree, ComplianceRegistry.KycStatus.APPROVED, 0);
        
        // Set enhanced KYC for compliance markets
        compliance.updateComplianceLevel(holder1, ComplianceRegistry.ComplianceLevel.ENHANCED);
        compliance.updateComplianceLevel(holder2, ComplianceRegistry.ComplianceLevel.ENHANCED);
        
        vm.stopPrank();
    }

    function testTokenIdGeneration() public {
        bytes32 projectId = keccak256("TEST_PROJECT_001");
        bytes32 methodology = keccak256("VCS_VM0001");
        
        uint256 tokenId = carbon.generateTokenId(
            EU_ETS,
            ALLOWANCE,
            2024,
            4, // Phase 4
            projectId,
            methodology
        );
        
        assertTrue(tokenId != 0);
        
        // Same parameters should generate same token ID
        uint256 tokenId2 = carbon.generateTokenId(
            EU_ETS,
            ALLOWANCE,
            2024,
            4,
            projectId,
            methodology
        );
        
        assertEq(tokenId, tokenId2);
    }

    function testMintEUETSAllowances() public {
        vm.startPrank(issuer);
        
        bytes32 serialHash = keccak256("EU_ETS_2024_PHASE4_001");
        bytes memory ipfsProof = "QmTestIPFSHash123";
        
        vm.expectEmit(true, true, false, true);
        emit CarbonMinted(0, holder1, 1000 ether, EU_ETS, ALLOWANCE, 2024, bytes32(0)); // tokenId will be computed
        
        uint256 tokenId = carbon.mintCarbon(
            holder1,
            EU_ETS,
            ALLOWANCE,
            2024,
            4, // Phase 4
            bytes32(0), // No project for allowances
            keccak256("EU_ALLOWANCE"),
            serialHash,
            1000 ether, // 1000 tCO2e
            ipfsProof
        );
        
        // Verify metadata
        CarbonAllowance1155.CarbonMetadata memory metadata = carbon.getCarbonMetadata(tokenId);
        assertEq(uint256(metadata.registry), uint256(EU_ETS));
        assertEq(uint256(metadata.creditType), uint256(ALLOWANCE));
        assertEq(metadata.vintage, 2024);
        assertEq(metadata.phase, 4);
        
        // Verify balance
        assertEq(carbon.balanceOf(holder1, tokenId), 1000 ether);
        
        // Verify serial binding
        assertEq(carbon.serialToToken(EU_ETS, serialHash), tokenId);
        
        vm.stopPrank();
    }

    function testMintVerraOffsets() public {
        vm.startPrank(issuer);
        
        bytes32 projectId = keccak256("VCS_2157_FOREST_CONSERVATION");
        bytes32 methodology = keccak256("VCS_VM0009");
        bytes32 serialHash = keccak256("VERRA_VCU_2024_001");
        bytes memory ipfsProof = "QmVerraProjectDoc456";
        
        uint256 tokenId = carbon.mintCarbon(
            holder1,
            VERRA_VCS,
            OFFSET,
            2023,
            0, // No phase for voluntary
            projectId,
            methodology,
            serialHash,
            500 ether, // 500 tCO2e
            ipfsProof
        );
        
        // Verify metadata
        CarbonAllowance1155.CarbonMetadata memory metadata = carbon.getCarbonMetadata(tokenId);
        assertEq(uint256(metadata.registry), uint256(VERRA_VCS));
        assertEq(uint256(metadata.creditType), uint256(OFFSET));
        assertEq(metadata.vintage, 2023);
        assertEq(metadata.projectId, projectId);
        assertEq(metadata.methodology, methodology);
        
        assertEq(carbon.balanceOf(holder1, tokenId), 500 ether);
        
        vm.stopPrank();
    }

    function testBatchMint() public {
        vm.startPrank(issuer);
        
        // Prepare batch data
        CarbonAllowance1155.CarbonRegistry[] memory registries = 
            new CarbonAllowance1155.CarbonRegistry[](2);
        registries[0] = EU_ETS;
        registries[1] = VERRA_VCS;
        
        CarbonAllowance1155.CreditType[] memory creditTypes = 
            new CarbonAllowance1155.CreditType[](2);
        creditTypes[0] = ALLOWANCE;
        creditTypes[1] = OFFSET;
        
        uint16[] memory vintages = new uint16[](2);
        vintages[0] = 2024;
        vintages[1] = 2023;
        
        uint8[] memory phases = new uint8[](2);
        phases[0] = 4;
        phases[1] = 0;
        
        bytes32[] memory projectIds = new bytes32[](2);
        projectIds[0] = bytes32(0);
        projectIds[1] = keccak256("BATCH_PROJECT");
        
        bytes32[] memory methodologies = new bytes32[](2);
        methodologies[0] = keccak256("EU_ALLOWANCE");
        methodologies[1] = keccak256("VCS_VM0010");
        
        bytes32[] memory serialHashes = new bytes32[](2);
        serialHashes[0] = keccak256("BATCH_EU_001");
        serialHashes[1] = keccak256("BATCH_VCS_001");
        
        uint256[] memory amounts = new uint256[](2);
        amounts[0] = 100 ether;
        amounts[1] = 200 ether;
        
        bytes[] memory ipfsCIDs = new bytes[](2);
        ipfsCIDs[0] = "QmBatchEU";
        ipfsCIDs[1] = "QmBatchVCS";
        
        carbon.batchMintCarbon(
            holder1,
            registries,
            creditTypes,
            vintages,
            phases,
            projectIds,
            methodologies,
            serialHashes,
            amounts,
            ipfsCIDs
        );
        
        // Verify both tokens were minted
        uint256 tokenId1 = carbon.generateTokenId(EU_ETS, ALLOWANCE, 2024, 4, bytes32(0), keccak256("EU_ALLOWANCE"));
        uint256 tokenId2 = carbon.generateTokenId(VERRA_VCS, OFFSET, 2023, 0, projectIds[1], methodologies[1]);
        
        assertEq(carbon.balanceOf(holder1, tokenId1), 100 ether);
        assertEq(carbon.balanceOf(holder1, tokenId2), 200 ether);
        
        vm.stopPrank();
    }

    function testRetireCredits() public {
        // Mint credits first
        vm.startPrank(issuer);
        uint256 tokenId = carbon.mintCarbon(
            holder1,
            VERRA_VCS,
            OFFSET,
            2023,
            0,
            keccak256("RETIREMENT_PROJECT"),
            keccak256("VCS_VM0001"),
            keccak256("RETIRE_SERIAL_001"),
            1000 ether,
            "QmRetirementProof"
        );
        vm.stopPrank();
        
        // Retire credits
        vm.startPrank(holder1);
        
        vm.expectEmit(true, true, false, false);
        emit CarbonRetired(tokenId, holder1, 300 ether, bytes32(0), "Corporate carbon neutrality", "");
        
        bytes32 retirementId = carbon.retire(
            tokenId,
            300 ether,
            "Corporate carbon neutrality",
            holder1
        );
        
        // Verify retirement
        assertTrue(retirementId != bytes32(0));
        assertEq(carbon.balanceOf(holder1, tokenId), 700 ether); // 1000 - 300
        assertEq(carbon.getTotalRetired(tokenId), 300 ether);
        
        // Verify retirement certificate
        bytes memory certificate = carbon.getRetirementCertificate(retirementId);
        assertTrue(certificate.length > 0);
        
        vm.stopPrank();
    }

    function testBatchRetire() public {
        // Mint multiple credits
        vm.startPrank(issuer);
        uint256 tokenId1 = carbon.mintCarbon(
            holder1, VERRA_VCS, OFFSET, 2023, 0, keccak256("PROJ1"), keccak256("VM001"), 
            keccak256("SERIAL1"), 500 ether, "QmProof1"
        );
        uint256 tokenId2 = carbon.mintCarbon(
            holder1, VERRA_VCS, OFFSET, 2023, 0, keccak256("PROJ2"), keccak256("VM002"), 
            keccak256("SERIAL2"), 300 ether, "QmProof2"
        );
        vm.stopPrank();
        
        // Batch retire
        vm.startPrank(holder1);
        uint256[] memory tokenIds = new uint256[](2);
        tokenIds[0] = tokenId1;
        tokenIds[1] = tokenId2;
        
        uint256[] memory amounts = new uint256[](2);
        amounts[0] = 200 ether;
        amounts[1] = 100 ether;
        
        bytes32[] memory retirementIds = carbon.batchRetire(
            tokenIds,
            amounts,
            "Batch corporate offset",
            holder1
        );
        
        assertEq(retirementIds.length, 2);
        assertEq(carbon.balanceOf(holder1, tokenId1), 300 ether);
        assertEq(carbon.balanceOf(holder1, tokenId2), 200 ether);
        assertEq(carbon.getTotalRetired(tokenId1), 200 ether);
        assertEq(carbon.getTotalRetired(tokenId2), 100 ether);
        
        vm.stopPrank();
    }

    function testCompliancePeriods() public {
        vm.startPrank(oracle);
        
        carbon.updateCompliancePeriod(EU_ETS, 5); // Move to Phase 5
        
        assertEq(carbon.currentCompliancePeriod(EU_ETS), 5);
        
        vm.stopPrank();
    }

    function testValidityCheck() public {
        // Mint old phase allowances
        vm.startPrank(issuer);
        uint256 tokenId = carbon.mintCarbon(
            holder1, EU_ETS, ALLOWANCE, 2024, 3, // Phase 3
            bytes32(0), keccak256("EU_ALLOWANCE"), keccak256("OLD_SERIAL"), 
            100 ether, "QmOldAllowance"
        );
        vm.stopPrank();
        
        // Set current period to Phase 4
        vm.prank(oracle);
        carbon.updateCompliancePeriod(EU_ETS, 4);
        
        // Old allowances should not be valid for current compliance
        assertFalse(carbon.isValidForCompliance(tokenId));
    }

    function testTransferRestrictions() public {
        // Mint credits to holder1
        vm.startPrank(issuer);
        uint256 tokenId = carbon.mintCarbon(
            holder1, VERRA_VCS, OFFSET, 2023, 0,
            keccak256("TRANSFER_PROJECT"), keccak256("VCS_VM001"),
            keccak256("TRANSFER_SERIAL"), 500 ether, "QmTransferTest"
        );
        vm.stopPrank();
        
        // Sanction holder2
        vm.prank(admin);
        compliance.updateSanctionsStatus(holder2, true);
        
        // Transfer to sanctioned address should fail
        vm.prank(holder1);
        vm.expectRevert("Recipient not compliant");
        carbon.safeTransferFrom(holder1, holder2, tokenId, 100 ether, "");
        
        // Remove sanctions
        vm.prank(admin);
        compliance.updateSanctionsStatus(holder2, false);
        
        // Now transfer should work
        vm.prank(holder1);
        carbon.safeTransferFrom(holder1, holder2, tokenId, 100 ether, "");
        
        assertEq(carbon.balanceOf(holder2, tokenId), 100 ether);
        assertEq(carbon.balanceOf(holder1, tokenId), 400 ether);
    }

    function testInvalidVintage() public {
        vm.startPrank(issuer);
        
        // Try to mint credits with invalid vintage (too old)
        vm.expectRevert(CarbonAllowance1155.InvalidVintage.selector);
        carbon.mintCarbon(
            holder1, VERRA_VCS, OFFSET, 2000, // Too old
            0, keccak256("PROJ"), keccak256("VM001"),
            keccak256("SERIAL"), 100 ether, "QmProof"
        );
        
        // Try to mint credits with vintage too far in future
        vm.expectRevert(CarbonAllowance1155.InvalidVintage.selector);
        carbon.mintCarbon(
            holder1, VERRA_VCS, OFFSET, 2050, // Too far in future
            0, keccak256("PROJ"), keccak256("VM001"),
            keccak256("SERIAL2"), 100 ether, "QmProof"
        );
        
        vm.stopPrank();
    }

    function testSerialBinding() public {
        vm.startPrank(issuer);
        
        bytes32 serialHash = keccak256("UNIQUE_SERIAL_001");
        
        // Mint first credit with serial
        carbon.mintCarbon(
            holder1, VERRA_VCS, OFFSET, 2023, 0,
            keccak256("PROJ1"), keccak256("VM001"),
            serialHash, 100 ether, "QmProof1"
        );
        
        // Try to mint with same serial - should fail
        vm.expectRevert(CarbonAllowance1155.SerialAlreadyBound.selector);
        carbon.mintCarbon(
            holder1, VERRA_VCS, OFFSET, 2023, 0,
            keccak256("PROJ2"), keccak256("VM002"),
            serialHash, 100 ether, "QmProof2"
        );
        
        vm.stopPrank();
    }

    function testRetirementCompliance() public {
        // Mint credits
        vm.startPrank(issuer);
        uint256 tokenId = carbon.mintCarbon(
            holder1, VERRA_VCS, OFFSET, 2023, 0,
            keccak256("RETIRE_PROJ"), keccak256("VCS_VM001"),
            keccak256("RETIRE_SERIAL"), 1000 ether, "QmRetireProof"
        );
        vm.stopPrank();
        
        // Remove approval from holder1
        vm.prank(admin);
        compliance.updateKycStatus(holder1, ComplianceRegistry.KycStatus.REJECTED, 0);
        
        // Should not be able to retire
        vm.prank(holder1);
        vm.expectRevert(CarbonAllowance1155.RetirementNotAllowed.selector);
        carbon.retire(tokenId, 100 ether, "Should fail", holder1);
        
        // Restore approval
        vm.prank(admin);
        compliance.updateKycStatus(holder1, ComplianceRegistry.KycStatus.APPROVED, 0);
        
        // Now retirement should work
        vm.prank(holder1);
        carbon.retire(tokenId, 100 ether, "Should work", holder1);
        
        assertEq(carbon.balanceOf(holder1, tokenId), 900 ether);
    }

    function testInsufficientBalance() public {
        // Mint small amount
        vm.startPrank(issuer);
        uint256 tokenId = carbon.mintCarbon(
            holder1, VERRA_VCS, OFFSET, 2023, 0,
            keccak256("SMALL_PROJ"), keccak256("VCS_VM001"),
            keccak256("SMALL_SERIAL"), 50 ether, "QmSmallProof"
        );
        vm.stopPrank();
        
        // Try to retire more than balance
        vm.prank(holder1);
        vm.expectRevert(CarbonAllowance1155.InsufficientBalance.selector);
        carbon.retire(tokenId, 100 ether, "Too much", holder1);
    }

    function testPauseFunction() public {
        // Mint credits
        vm.startPrank(issuer);
        uint256 tokenId = carbon.mintCarbon(
            holder1, VERRA_VCS, OFFSET, 2023, 0,
            keccak256("PAUSE_PROJ"), keccak256("VCS_VM001"),
            keccak256("PAUSE_SERIAL"), 100 ether, "QmPauseProof"
        );
        vm.stopPrank();
        
        // Pause contract
        vm.prank(admin);
        carbon.pause();
        
        // Transfers should fail
        vm.prank(holder1);
        vm.expectRevert("Pausable: paused");
        carbon.safeTransferFrom(holder1, holder2, tokenId, 50 ether, "");
        
        // Retirements should fail
        vm.prank(holder1);
        vm.expectRevert("Pausable: paused");
        carbon.retire(tokenId, 50 ether, "Paused", holder1);
        
        // Unpause
        vm.prank(admin);
        carbon.unpause();
        
        // Now should work
        vm.prank(holder1);
        carbon.retire(tokenId, 50 ether, "Unpaused", holder1);
        
        assertEq(carbon.balanceOf(holder1, tokenId), 50 ether);
    }

    function testMinimumRetirementAmounts() public {
        // Mint Verra credits (has minimum 1 tCO2e requirement)
        vm.startPrank(issuer);
        uint256 tokenId = carbon.mintCarbon(
            holder1, VERRA_VCS, OFFSET, 2023, 0,
            keccak256("MIN_PROJ"), keccak256("VCS_VM001"),
            keccak256("MIN_SERIAL"), 2 ether, "QmMinProof"
        );
        vm.stopPrank();
        
        // Try to retire less than minimum
        vm.prank(holder1);
        vm.expectRevert(CarbonAllowance1155.RetirementNotAllowed.selector);
        carbon.retire(tokenId, 0.5 ether, "Too small", holder1);
        
        // Minimum amount should work
        vm.prank(holder1);
        carbon.retire(tokenId, 1 ether, "Minimum OK", holder1);
        
        assertEq(carbon.balanceOf(holder1, tokenId), 1 ether);
    }
}