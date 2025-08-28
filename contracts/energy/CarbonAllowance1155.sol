// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import "@openzeppelin/contracts-upgradeable/token/ERC1155/ERC1155Upgradeable.sol";
import "@openzeppelin/contracts-upgradeable/access/AccessControlUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/security/PausableUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/security/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import "../ComplianceRegistry.sol";

/**
 * @title CarbonAllowance1155 - Carbon Credits & Allowances with Retirement Mirror
 * @notice Handles EU ETS, California Cap-and-Trade, voluntary carbon credits (Verra VCS, Gold Standard)
 * @dev Token ID encodes registry|vintage|phase|project|creditType for precise tracking
 */
contract CarbonAllowance1155 is 
    ERC1155Upgradeable,
    AccessControlUpgradeable,
    PausableUpgradeable,
    ReentrancyGuardUpgradeable,
    UUPSUpgradeable
{
    // ========== ROLES ==========
    bytes32 public constant ISSUER_ROLE = keccak256("ISSUER_ROLE");
    bytes32 public constant REGISTRY_ROLE = keccak256("REGISTRY_ROLE");
    bytes32 public constant RETIREMENT_ROLE = keccak256("RETIREMENT_ROLE");
    bytes32 public constant ORACLE_ROLE = keccak256("ORACLE_ROLE");

    // ========== CARBON CREDIT TYPES ==========
    enum CarbonRegistry {
        EU_ETS,          // European Union Emissions Trading System
        CALIFORNIA_CAT,  // California Cap-and-Trade
        RGGI,           // Regional Greenhouse Gas Initiative
        VERRA_VCS,      // Verified Carbon Standard
        GOLD_STANDARD,  // Gold Standard for Global Goals
        CDM,            // Clean Development Mechanism
        VOLUNTARY       // Other voluntary standards
    }

    enum CreditType {
        ALLOWANCE,      // Cap-and-trade allowances (fungible)
        OFFSET,         // Carbon offsets (project-specific)
        REMOVAL,        // Direct air capture / removal
        AVOIDANCE,      // Emissions avoidance projects
        REDUCTION       // Emissions reduction projects
    }

    // ========== CARBON ALLOWANCE METADATA ==========
    struct CarbonMetadata {
        CarbonRegistry registry;
        CreditType creditType;
        uint16 vintage;         // Year of vintage (e.g., 2024)
        uint8 phase;           // Phase for compliance markets (EU ETS Phase 4, etc.)
        bytes32 projectId;     // Project identifier for offsets
        bytes32 methodology;   // Methodology used (e.g., "ACM0002", "AMS-II.D")
        uint256 issuanceDate; // Timestamp of issuance
        bytes ipfsCID;        // IPFS link to project documentation
    }

    // ========== STATE VARIABLES ==========
    ComplianceRegistry public complianceRegistry;
    
    // Token ID => Carbon metadata
    mapping(uint256 => CarbonMetadata) public carbonData;
    
    // Track retired credits (tokenId => retired amount)
    mapping(uint256 => uint256) public retired;
    
    // Registry-specific serial tracking (prevents double-issuance)
    // registry => serialHash => tokenId
    mapping(CarbonRegistry => mapping(bytes32 => uint256)) public serialToToken;
    
    // Track active compliance periods
    mapping(CarbonRegistry => uint256) public currentCompliancePeriod;
    
    // Retirement certificates (retirementId => IPFS CID)
    mapping(bytes32 => bytes) public retirementCertificates;
    uint256 public nextRetirementId;

    // ========== EVENTS ==========
    event CarbonMinted(
        uint256 indexed tokenId,
        address indexed to,
        uint256 amount,
        CarbonRegistry indexed registry,
        CreditType creditType,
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
    
    event SerialBound(
        CarbonRegistry indexed registry,
        bytes32 indexed serialHash,
        uint256 indexed tokenId,
        uint256 amount
    );
    
    event CompliancePeriodUpdated(
        CarbonRegistry indexed registry,
        uint256 oldPeriod,
        uint256 newPeriod
    );

    // ========== ERRORS ==========
    error InvalidRegistry();
    error SerialAlreadyBound();
    error InsufficientBalance();
    error InvalidVintage();
    error RetirementNotAllowed();
    error ExpiredCredit();
    error InvalidCompliancePeriod();

    // ========== INITIALIZER ==========
    function initialize(
        string memory uri,
        address _complianceRegistry,
        address admin
    ) public initializer {
        __ERC1155_init(uri);
        __AccessControl_init();
        __Pausable_init();
        __ReentrancyGuard_init();
        __UUPSUpgradeable_init();

        complianceRegistry = ComplianceRegistry(_complianceRegistry);
        
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(ISSUER_ROLE, admin);
        _grantRole(REGISTRY_ROLE, admin);
        
        nextRetirementId = 1;
    }

    // ========== TOKEN ID ENCODING ==========
    /**
     * @dev Generate token ID from carbon credit parameters
     * @param registry Carbon registry enum
     * @param creditType Type of carbon credit
     * @param vintage Year of vintage
     * @param phase Compliance phase (0 for voluntary)
     * @param projectId Project identifier (empty for allowances)
     * @param methodology Methodology identifier
     */
    function generateTokenId(
        CarbonRegistry registry,
        CreditType creditType,
        uint16 vintage,
        uint8 phase,
        bytes32 projectId,
        bytes32 methodology
    ) public pure returns (uint256) {
        return uint256(keccak256(abi.encode(
            registry,
            creditType,
            vintage,
            phase,
            projectId,
            methodology
        )));
    }

    // ========== MINTING FUNCTIONS ==========
    /**
     * @dev Mint carbon allowances/credits with registry serial binding
     */
    function mintCarbon(
        address to,
        CarbonRegistry registry,
        CreditType creditType,
        uint16 vintage,
        uint8 phase,
        bytes32 projectId,
        bytes32 methodology,
        bytes32 serialHash,
        uint256 amount,
        bytes memory ipfsCID
    ) external onlyRole(ISSUER_ROLE) whenNotPaused returns (uint256) {
        // Validate inputs
        if (vintage < 2005 || vintage > block.timestamp / 365 days + 1970 + 10) {
            revert InvalidVintage();
        }
        
        // Check compliance
        if (!_checkCarbonCompliance(to, registry, creditType)) {
            revert RetirementNotAllowed();
        }

        // Generate token ID
        uint256 tokenId = generateTokenId(registry, creditType, vintage, phase, projectId, methodology);
        
        // Bind serial to prevent double-issuance
        if (serialToToken[registry][serialHash] != 0) {
            revert SerialAlreadyBound();
        }
        serialToToken[registry][serialHash] = tokenId;
        
        // Store metadata
        carbonData[tokenId] = CarbonMetadata({
            registry: registry,
            creditType: creditType,
            vintage: vintage,
            phase: phase,
            projectId: projectId,
            methodology: methodology,
            issuanceDate: block.timestamp,
            ipfsCID: ipfsCID
        });
        
        // Mint tokens
        _mint(to, tokenId, amount, "");
        
        emit CarbonMinted(tokenId, to, amount, registry, creditType, vintage, projectId);
        emit SerialBound(registry, serialHash, tokenId, amount);
        
        return tokenId;
    }

    /**
     * @dev Batch mint carbon credits
     */
    function batchMintCarbon(
        address to,
        CarbonRegistry[] memory registries,
        CreditType[] memory creditTypes,
        uint16[] memory vintages,
        uint8[] memory phases,
        bytes32[] memory projectIds,
        bytes32[] memory methodologies,
        bytes32[] memory serialHashes,
        uint256[] memory amounts,
        bytes[] memory ipfsCIDs
    ) external onlyRole(ISSUER_ROLE) whenNotPaused {
        require(
            registries.length == creditTypes.length &&
            creditTypes.length == vintages.length &&
            vintages.length == amounts.length,
            "Array length mismatch"
        );

        for (uint256 i = 0; i < registries.length; i++) {
            mintCarbon(
                to,
                registries[i],
                creditTypes[i],
                vintages[i],
                phases[i],
                projectIds[i],
                methodologies[i],
                serialHashes[i],
                amounts[i],
                ipfsCIDs[i]
            );
        }
    }

    // ========== RETIREMENT FUNCTIONS ==========
    /**
     * @dev Retire carbon credits permanently
     * @param tokenId Carbon credit token ID
     * @param amount Amount to retire (in tCO2e)
     * @param purpose Reason for retirement
     * @param beneficiary Entity on whose behalf credits are retired
     */
    function retire(
        uint256 tokenId,
        uint256 amount,
        string memory purpose,
        address beneficiary
    ) external nonReentrant whenNotPaused returns (bytes32) {
        // Check balance
        if (balanceOf(msg.sender, tokenId) < amount) {
            revert InsufficientBalance();
        }
        
        // Check if retirement is allowed
        if (!_checkRetirementCompliance(msg.sender, tokenId, amount)) {
            revert RetirementNotAllowed();
        }
        
        // Check credit hasn't expired
        CarbonMetadata memory metadata = carbonData[tokenId];
        if (_isCreditExpired(metadata)) {
            revert ExpiredCredit();
        }
        
        // Burn tokens
        _burn(msg.sender, tokenId, amount);
        
        // Update retired tracking
        retired[tokenId] += amount;
        
        // Generate retirement certificate
        bytes32 retirementId = keccak256(abi.encode(
            tokenId,
            msg.sender,
            beneficiary,
            amount,
            block.timestamp,
            nextRetirementId++
        ));
        
        // Generate retirement certificate IPFS metadata
        bytes memory certificateCID = _generateRetirementCertificate(
            retirementId,
            tokenId,
            amount,
            purpose,
            beneficiary,
            metadata
        );
        
        retirementCertificates[retirementId] = certificateCID;
        
        emit CarbonRetired(tokenId, msg.sender, amount, retirementId, purpose, certificateCID);
        
        return retirementId;
    }

    /**
     * @dev Batch retire multiple carbon credit types
     */
    function batchRetire(
        uint256[] memory tokenIds,
        uint256[] memory amounts,
        string memory purpose,
        address beneficiary
    ) external nonReentrant whenNotPaused returns (bytes32[] memory) {
        require(tokenIds.length == amounts.length, "Array length mismatch");
        
        bytes32[] memory retirementIds = new bytes32[](tokenIds.length);
        
        for (uint256 i = 0; i < tokenIds.length; i++) {
            retirementIds[i] = retire(tokenIds[i], amounts[i], purpose, beneficiary);
        }
        
        return retirementIds;
    }

    // ========== COMPLIANCE PERIOD MANAGEMENT ==========
    /**
     * @dev Update compliance period for a registry (EU ETS phases, CA periods)
     */
    function updateCompliancePeriod(
        CarbonRegistry registry,
        uint256 newPeriod
    ) external onlyRole(ORACLE_ROLE) {
        uint256 oldPeriod = currentCompliancePeriod[registry];
        currentCompliancePeriod[registry] = newPeriod;
        
        emit CompliancePeriodUpdated(registry, oldPeriod, newPeriod);
    }

    // ========== VIEW FUNCTIONS ==========
    /**
     * @dev Get carbon credit metadata
     */
    function getCarbonMetadata(uint256 tokenId) external view returns (CarbonMetadata memory) {
        return carbonData[tokenId];
    }

    /**
     * @dev Get retirement certificate CID
     */
    function getRetirementCertificate(bytes32 retirementId) external view returns (bytes memory) {
        return retirementCertificates[retirementId];
    }

    /**
     * @dev Check if credits are valid for compliance use
     */
    function isValidForCompliance(uint256 tokenId) external view returns (bool) {
        CarbonMetadata memory metadata = carbonData[tokenId];
        
        // Check if credit has expired
        if (_isCreditExpired(metadata)) {
            return false;
        }
        
        // Check compliance period validity
        if (metadata.registry == CarbonRegistry.EU_ETS || 
            metadata.registry == CarbonRegistry.CALIFORNIA_CAT) {
            uint256 currentPeriod = currentCompliancePeriod[metadata.registry];
            if (metadata.phase < currentPeriod) {
                return false;
            }
        }
        
        return true;
    }

    /**
     * @dev Get total retired amount for a token
     */
    function getTotalRetired(uint256 tokenId) external view returns (uint256) {
        return retired[tokenId];
    }

    /**
     * @dev Get circulating supply (total - retired)
     */
    function getCirculatingSupply(uint256 tokenId) external view returns (uint256) {
        return totalSupply(tokenId) + retired[tokenId] - retired[tokenId]; // totalSupply already excludes burned
    }

    // ========== INTERNAL FUNCTIONS ==========
    function _checkCarbonCompliance(
        address account,
        CarbonRegistry registry,
        CreditType creditType
    ) internal view returns (bool) {
        if (address(complianceRegistry) == address(0)) return true;
        
        // Check if account is approved for carbon trading
        if (!complianceRegistry.isApproved(account)) return false;
        if (complianceRegistry.isSanctioned(account)) return false;
        
        // Additional registry-specific checks
        if (registry == CarbonRegistry.EU_ETS || registry == CarbonRegistry.CALIFORNIA_CAT) {
            // Compliance markets require enhanced KYC
            try complianceRegistry.getKycLevel(account) returns (ComplianceRegistry.ComplianceLevel level) {
                return level >= ComplianceRegistry.ComplianceLevel.ENHANCED;
            } catch {
                return false;
            }
        }
        
        return true;
    }

    function _checkRetirementCompliance(
        address account,
        uint256 tokenId,
        uint256 amount
    ) internal view returns (bool) {
        // Basic compliance checks
        if (!_checkCarbonCompliance(account, carbonData[tokenId].registry, carbonData[tokenId].creditType)) {
            return false;
        }
        
        // Check minimum retirement amounts for certain registries
        CarbonMetadata memory metadata = carbonData[tokenId];
        if (metadata.registry == CarbonRegistry.VERRA_VCS || metadata.registry == CarbonRegistry.GOLD_STANDARD) {
            if (amount < 1 ether) { // Minimum 1 tCO2e
                return false;
            }
        }
        
        return true;
    }

    function _isCreditExpired(CarbonMetadata memory metadata) internal view returns (bool) {
        // EU ETS allowances don't expire within a phase
        if (metadata.registry == CarbonRegistry.EU_ETS) {
            return false;
        }
        
        // California allowances expire after 8 years
        if (metadata.registry == CarbonRegistry.CALIFORNIA_CAT) {
            return block.timestamp > metadata.issuanceDate + (8 * 365 days);
        }
        
        // Voluntary credits typically expire after 15 years
        if (metadata.registry == CarbonRegistry.VERRA_VCS || 
            metadata.registry == CarbonRegistry.GOLD_STANDARD) {
            return block.timestamp > metadata.issuanceDate + (15 * 365 days);
        }
        
        return false;
    }

    function _generateRetirementCertificate(
        bytes32 retirementId,
        uint256 tokenId,
        uint256 amount,
        string memory purpose,
        address beneficiary,
        CarbonMetadata memory metadata
    ) internal view returns (bytes memory) {
        // In production, this would generate IPFS metadata and return CID
        // For now, return encoded certificate data
        return abi.encode(
            retirementId,
            tokenId,
            amount,
            purpose,
            beneficiary,
            msg.sender,
            block.timestamp,
            metadata
        );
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
        
        // Check compliance for transfers
        if (from != address(0) && to != address(0)) {
            for (uint256 i = 0; i < ids.length; i++) {
                CarbonMetadata memory metadata = carbonData[ids[i]];
                require(
                    _checkCarbonCompliance(to, metadata.registry, metadata.creditType),
                    "Recipient not compliant"
                );
            }
        }
    }

    // ========== ADMIN FUNCTIONS ==========
    function updateComplianceRegistry(address _complianceRegistry) external onlyRole(DEFAULT_ADMIN_ROLE) {
        complianceRegistry = ComplianceRegistry(_complianceRegistry);
    }

    function pause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(DEFAULT_ADMIN_ROLE) {
        _unpause();
    }

    function _authorizeUpgrade(address newImplementation) internal override onlyRole(DEFAULT_ADMIN_ROLE) {}

    // ========== ERC-165 ==========
    function supportsInterface(bytes4 interfaceId) public view virtual override(ERC1155Upgradeable, AccessControlUpgradeable) returns (bool) {
        return super.supportsInterface(interfaceId);
    }
}