// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/token/ERC721/extensions/ERC721URIStorage.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Strings.sol";

/// @title Hydro TLD Registry
/// @notice Premium water rights domain registry with RWA tokenization and AI integration
contract HydroTLD is ERC721URIStorage, Ownable, ReentrancyGuard {
    uint256 public nextDomainId;
    
    /// @notice Water rights categories
    enum WaterRightsType { 
        SPRING_SOURCE,      // Natural springs (Vortex Spring type)
        SURFACE_WATER,      // Rivers, lakes, reservoirs  
        GROUNDWATER,        // Wells, aquifers
        TREATMENT_FACILITY, // Water treatment plants
        DISTRIBUTION,       // Municipal water systems
        INDUSTRIAL_USE,     // Manufacturing, cooling
        AGRICULTURAL,       // Irrigation, livestock
        BOTTLING_FACILITY   // Commercial bottling operations
    }
    
    enum PricingTier { STANDARD, PREMIUM, ULTRA_PREMIUM, INSTITUTIONAL }
    enum ComplianceLevel { BASIC, ENHANCED, REGULATORY, INSTITUTIONAL }
    
    /// @notice Water-specific metadata with RWA integration
    struct HydroMetadata {
        WaterRightsType rightsType;
        PricingTier pricingTier;
        ComplianceLevel complianceLevel;
        uint256 dailyAllocationGPD;    // Gallons per day allocation
        uint256 annualVolumeAcreFeet;  // Annual volume in acre-feet
        string sourceLocation;         // GPS coordinates or legal description
        string waterQualityProfile;    // pH, minerals, contaminants (IPFS)
        uint256 facilityValue;        // USD value of associated facilities
        bool sustainabilityCertified; // ESG compliance status
        uint256 lastInspectionDate;   // Regulatory compliance date
        string permitDocumentsIPFS;   // All permits and legal docs
        address tokenBoundAccount;    // ERC-6551 vault account
        uint256 reserveBackingUSD;    // Proof-of-Reserve backing amount
        bool aiAssistantEnabled;      // AI integration for management
    }
    
    /// @notice AI Assistant integration
    struct AIAssistant {
        string assistantId;           // Unique AI assistant identifier
        string knowledgeBaseIPFS;     // IPFS hash of training data
        bool isActive;                // Assistant availability status
        uint256 queryCount;          // Number of queries processed
        uint256 lastTrainingUpdate;  // Last knowledge base update
        string[] capabilities;        // Available AI capabilities
    }
    
    /// @notice Domain mappings
    mapping(string => uint256) public domainToTokenId;
    mapping(uint256 => string) public tokenIdToDomain;
    mapping(string => address) public domainResolution;
    mapping(address => string) public reverseResolution;
    mapping(uint256 => address) public domainVaults;
    mapping(uint256 => HydroMetadata) public hydroMetadata;
    mapping(uint256 => AIAssistant) public domainAI;
    
    /// @notice Pricing structure (in wei) - Premium water rights pricing
    mapping(PricingTier => uint256) public tierPricing;
    mapping(ComplianceLevel => uint256) public compliancePremium;
    
    /// @notice Authorized water inspectors and regulators
    mapping(address => bool) public authorizedInspectors;
    mapping(address => bool) public certifiedAppraisers;
    
    /// @notice Water quality oracles for real-time monitoring
    mapping(uint256 => address) public qualityOracles;
    mapping(uint256 => uint256) public lastQualityUpdate;
    
    event HydroDomainMinted(uint256 indexed tokenId, string indexed domainName, address indexed to, WaterRightsType rightsType);
    event WaterQualityUpdated(uint256 indexed tokenId, string qualityProfile, address oracle);
    event AIAssistantDeployed(uint256 indexed tokenId, string assistantId, string knowledgeBase);
    event ComplianceVerified(uint256 indexed tokenId, ComplianceLevel level, address inspector);
    event ReserveBackingUpdated(uint256 indexed tokenId, uint256 newAmount, address appraiser);
    event ISO20022WaterMessage(uint256 indexed tokenId, string messageType, uint256 transactionValue);
    event SustainabilityAudit(uint256 indexed tokenId, bool certified, string auditReportIPFS);
    event AIQueryProcessed(uint256 indexed tokenId, string query, string response);
    
    constructor(address initialOwner) 
        ERC721("Hydro Digital Water Rights", "HYDRO") 
        Ownable(initialOwner) 
    {
        // Ultra-premium water rights pricing
        tierPricing[PricingTier.STANDARD] = 1 ether;          // ~$2,500
        tierPricing[PricingTier.PREMIUM] = 10 ether;          // ~$25,000  
        tierPricing[PricingTier.ULTRA_PREMIUM] = 50 ether;    // ~$125,000
        tierPricing[PricingTier.INSTITUTIONAL] = 200 ether;   // ~$500,000
        
        // Compliance premiums
        compliancePremium[ComplianceLevel.BASIC] = 0;
        compliancePremium[ComplianceLevel.ENHANCED] = 1 ether;      // +$2,500
        compliancePremium[ComplianceLevel.REGULATORY] = 5 ether;    // +$12,500
        compliancePremium[ComplianceLevel.INSTITUTIONAL] = 20 ether; // +$50,000
    }
    
    /// @notice Mint premium water rights domain with AI integration
    function mintHydroDomain(
        address to,
        string memory domainName,
        string memory ipfsCID,
        WaterRightsType rightsType,
        PricingTier pricingTier,
        ComplianceLevel complianceLevel,
        uint256 dailyAllocationGPD,
        string memory sourceLocation,
        uint256 facilityValue,
        bool enableAI
    ) external payable onlyOwner nonReentrant {
        require(bytes(domainName).length > 0, "Domain name cannot be empty");
        require(domainToTokenId[domainName] == 0, "Domain already exists");
        
        uint256 totalCost = tierPricing[pricingTier] + compliancePremium[complianceLevel];
        require(msg.value >= totalCost, "Insufficient payment");
        
        uint256 tokenId = ++nextDomainId;
        
        // Standard domain setup
        domainToTokenId[domainName] = tokenId;
        tokenIdToDomain[tokenId] = domainName;
        domainResolution[domainName] = to;
        
        // Water rights-specific metadata
        hydroMetadata[tokenId] = HydroMetadata({
            rightsType: rightsType,
            pricingTier: pricingTier,
            complianceLevel: complianceLevel,
            dailyAllocationGPD: dailyAllocationGPD,
            annualVolumeAcreFeet: 0, // To be calculated from GPD
            sourceLocation: sourceLocation,
            waterQualityProfile: ipfsCID,
            facilityValue: facilityValue,
            sustainabilityCertified: false,
            lastInspectionDate: 0,
            permitDocumentsIPFS: ipfsCID,
            tokenBoundAccount: address(0), // To be set after ERC-6551 deployment
            reserveBackingUSD: 0,
            aiAssistantEnabled: enableAI
        });
        
        // Deploy AI assistant if requested
        if (enableAI) {
            _deployAIAssistant(tokenId, rightsType);
        }
        
        _safeMint(to, tokenId);
        _setTokenURI(tokenId, string(abi.encodePacked("ipfs://", ipfsCID)));
        
        emit HydroDomainMinted(tokenId, domainName, to, rightsType);
        emit ISO20022WaterMessage(tokenId, "pacs.008.001.12", facilityValue);
        
        // Refund excess
        if (msg.value > totalCost) {
            payable(msg.sender).transfer(msg.value - totalCost);
        }
    }
    
    /// @notice Deploy AI assistant for water domain management
    function _deployAIAssistant(uint256 tokenId, WaterRightsType rightsType) internal {
        string memory assistantId = string(abi.encodePacked("HYDRO-AI-", Strings.toString(tokenId)));
        
        // Define capabilities based on water rights type
        string[] memory capabilities;
        if (rightsType == WaterRightsType.SPRING_SOURCE) {
            capabilities = new string[](5);
            capabilities[0] = "spring_flow_analysis";
            capabilities[1] = "water_quality_monitoring";
            capabilities[2] = "facility_optimization";
            capabilities[3] = "compliance_tracking";
            capabilities[4] = "market_analysis";
        } else if (rightsType == WaterRightsType.BOTTLING_FACILITY) {
            capabilities = new string[](6);
            capabilities[0] = "production_optimization";
            capabilities[1] = "quality_assurance";
            capabilities[2] = "inventory_management";
            capabilities[3] = "regulatory_compliance";
            capabilities[4] = "market_pricing";
            capabilities[5] = "sustainability_reporting";
        }
        
        domainAI[tokenId] = AIAssistant({
            assistantId: assistantId,
            knowledgeBaseIPFS: "QmWaterRightsKnowledgeBase...", // Placeholder
            isActive: true,
            queryCount: 0,
            lastTrainingUpdate: block.timestamp,
            capabilities: capabilities
        });
        
        emit AIAssistantDeployed(tokenId, assistantId, "QmWaterRightsKnowledgeBase...");
    }
    
    /// @notice Update water quality profile via authorized oracle
    function updateWaterQuality(
        uint256 tokenId,
        string memory qualityProfileIPFS,
        uint256 pH_x100,        // pH * 100 for precision (e.g., 780 = pH 7.80)
        bool contaminantsND      // Non-detect for regulated contaminants
    ) external {
        require(authorizedInspectors[msg.sender] || qualityOracles[tokenId] == msg.sender, "Not authorized");
        require(_ownerOf(tokenId) != address(0), "Token does not exist");
        
        hydroMetadata[tokenId].waterQualityProfile = qualityProfileIPFS;
        lastQualityUpdate[tokenId] = block.timestamp;
        
        // If contaminants are ND and pH is optimal (6.5-8.5), mark as premium quality
        if (contaminantsND && pH_x100 >= 650 && pH_x100 <= 850) {
            hydroMetadata[tokenId].sustainabilityCertified = true;
        }
        
        emit WaterQualityUpdated(tokenId, qualityProfileIPFS, msg.sender);
    }
    
    /// @notice AI assistant query processing
    function processAIQuery(
        uint256 tokenId,
        string memory query
    ) external returns (string memory response) {
        require(_ownerOf(tokenId) != address(0), "Token does not exist");
        require(hydroMetadata[tokenId].aiAssistantEnabled, "AI assistant not enabled");
        require(domainAI[tokenId].isActive, "AI assistant inactive");
        
        // Increment query counter
        domainAI[tokenId].queryCount++;
        
        // Generate contextual response based on query and domain type
        response = _generateAIResponse(tokenId, query);
        
        emit AIQueryProcessed(tokenId, query, response);
        return response;
    }
    
    /// @notice Generate AI response based on domain context
    function _generateAIResponse(uint256 tokenId, string memory query) internal view returns (string memory) {
        HydroMetadata memory metadata = hydroMetadata[tokenId];
        
        // Simple response logic based on query keywords
        bytes32 queryHash = keccak256(abi.encodePacked(query));
        
        if (queryHash == keccak256("water quality")) {
            return string(abi.encodePacked(
                "Water Quality Analysis: Source location ", metadata.sourceLocation,
                ". Daily allocation: ", Strings.toString(metadata.dailyAllocationGPD), " GPD. ",
                "Quality profile: ", metadata.waterQualityProfile,
                ". Sustainability certified: ", metadata.sustainabilityCertified ? "Yes" : "No"
            ));
        } else if (queryHash == keccak256("facility value")) {
            return string(abi.encodePacked(
                "Facility Valuation: Current value $", Strings.toString(metadata.facilityValue),
                ". Reserve backing: $", Strings.toString(metadata.reserveBackingUSD),
                ". Compliance level: ", _complianceLevelToString(metadata.complianceLevel)
            ));
        } else {
            return "I can help with water quality analysis, facility valuation, compliance tracking, and market insights. Please ask specific questions about your water rights domain.";
        }
    }
    
    /// @notice Update reserve backing with Proof-of-Reserve
    function updateReserveBacking(
        uint256 tokenId,
        uint256 newBackingAmount,
        string memory auditReportIPFS
    ) external {
        require(certifiedAppraisers[msg.sender], "Not certified appraiser");
        require(_ownerOf(tokenId) != address(0), "Token does not exist");
        
        hydroMetadata[tokenId].reserveBackingUSD = newBackingAmount;
        hydroMetadata[tokenId].permitDocumentsIPFS = auditReportIPFS;
        
        emit ReserveBackingUpdated(tokenId, newBackingAmount, msg.sender);
    }
    
    /// @notice Sustainability audit and certification
    function recordSustainabilityAudit(
        uint256 tokenId,
        bool certified,
        string memory auditReportIPFS
    ) external {
        require(authorizedInspectors[msg.sender], "Not authorized inspector");
        require(_ownerOf(tokenId) != address(0), "Token does not exist");
        
        hydroMetadata[tokenId].sustainabilityCertified = certified;
        hydroMetadata[tokenId].lastInspectionDate = block.timestamp;
        hydroMetadata[tokenId].permitDocumentsIPFS = auditReportIPFS;
        
        emit SustainabilityAudit(tokenId, certified, auditReportIPFS);
    }
    
    /// @notice Get complete hydro metadata
    function getHydroMetadata(uint256 tokenId) external view returns (HydroMetadata memory) {
        return hydroMetadata[tokenId];
    }
    
    /// @notice Get AI assistant information
    function getAIAssistant(uint256 tokenId) external view returns (AIAssistant memory) {
        return domainAI[tokenId];
    }
    
    /// @notice Calculate water value based on allocation and market rates
    function calculateWaterValue(uint256 tokenId) external view returns (uint256 estimatedValueUSD) {
        HydroMetadata memory metadata = hydroMetadata[tokenId];
        
        // Base calculation: $0.002 per gallon for premium water rights
        uint256 dailyValue = metadata.dailyAllocationGPD * 2; // 0.002 USD in wei equivalent
        uint256 annualValue = dailyValue * 365;
        
        // Premium multipliers based on type and certification
        uint256 multiplier = 100; // Base 1.0x
        
        if (metadata.rightsType == WaterRightsType.SPRING_SOURCE) {
            multiplier = 300; // 3.0x for premium springs
        } else if (metadata.rightsType == WaterRightsType.BOTTLING_FACILITY) {
            multiplier = 250; // 2.5x for commercial facilities
        }
        
        if (metadata.sustainabilityCertified) {
            multiplier = multiplier * 120 / 100; // 20% sustainability premium
        }
        
        estimatedValueUSD = (annualValue * multiplier) / 100;
        return estimatedValueUSD;
    }
    
    /// @notice Admin functions
    function setAuthorizedInspector(address inspector, bool authorized) external onlyOwner {
        authorizedInspectors[inspector] = authorized;
    }
    
    function setCertifiedAppraiser(address appraiser, bool certified) external onlyOwner {
        certifiedAppraisers[appraiser] = certified;
    }
    
    function setQualityOracle(uint256 tokenId, address oracle) external onlyOwner {
        qualityOracles[tokenId] = oracle;
    }
    
    function updateTierPricing(PricingTier tier, uint256 newPrice) external onlyOwner {
        tierPricing[tier] = newPrice;
    }
    
    function updateCompliancePremium(ComplianceLevel level, uint256 premium) external onlyOwner {
        compliancePremium[level] = premium;
    }
    
    /// @notice Standard domain functions
    function resolveDomain(string memory domainName) external view returns (address) {
        return domainResolution[domainName];
    }
    
    function setPrimaryDomain(string memory domainName) external {
        uint256 tokenId = domainToTokenId[domainName];
        require(tokenId != 0, "Domain does not exist");
        require(ownerOf(tokenId) == msg.sender, "Not domain owner");
        
        reverseResolution[msg.sender] = domainName;
        domainResolution[domainName] = msg.sender;
    }
    
    function bindVault(uint256 tokenId, address vaultAddress) external onlyOwner {
        require(_ownerOf(tokenId) != address(0), "Token does not exist");
        domainVaults[tokenId] = vaultAddress;
        hydroMetadata[tokenId].tokenBoundAccount = vaultAddress;
    }
    
    function withdraw() external onlyOwner {
        payable(owner()).transfer(address(this).balance);
    }
    
    /// @notice Utility functions
    function _complianceLevelToString(ComplianceLevel level) internal pure returns (string memory) {
        if (level == ComplianceLevel.BASIC) return "Basic";
        if (level == ComplianceLevel.ENHANCED) return "Enhanced";
        if (level == ComplianceLevel.REGULATORY) return "Regulatory";
        if (level == ComplianceLevel.INSTITUTIONAL) return "Institutional";
        return "Unknown";
    }
    
    /// @notice Check if water rights meet institutional investment criteria
    function isInstitutionalGrade(uint256 tokenId) external view returns (bool) {
        HydroMetadata memory metadata = hydroMetadata[tokenId];
        
        return metadata.complianceLevel >= ComplianceLevel.REGULATORY &&
               metadata.sustainabilityCertified &&
               metadata.reserveBackingUSD > 1000000 && // >$1M backing
               (block.timestamp - metadata.lastInspectionDate) < 365 days;
    }
}