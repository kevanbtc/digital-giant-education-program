/**
 * @title Regulatory Export Type Definitions
 * @notice Type definitions for institutional-grade regulatory reporting
 */

export interface ExportConfig {
  subgraphEndpoint: string;
  aws: {
    region: string;
    accessKeyId: string;
    secretAccessKey: string;
    s3Bucket: string;
    snsTopicArn: string;
    errorTopicArn: string;
  };
  regulatoryEndpoints: {
    cftc: string;
    sec: string;
    ferc: string;
    esma: string; // European Securities and Markets Authority
    cysec: string; // Cyprus Securities and Exchange Commission
  };
}

export interface RegulatoryReport {
  reportType: 'DAILY_RISK' | 'WEEKLY_POSITION' | 'MONTHLY_COMPLIANCE' | 'QUARTERLY_ESG' | 'ANNUAL_SUMMARY';
  reportingPeriod: string;
  generatedAt: string;
  reportingEntity: string;
  data: any;
}

export interface ISO20022Message {
  messageType: string; // "pacs.008", "camt.056", etc.
  xmlContent: string;
  eventId: string;
  timestamp: number;
}

export interface CFTCReport {
  reportingEntity: string;
  reportDate: string;
  swapDealer: boolean;
  majorSwapParticipant: boolean;
  totalSwapPositions: number;
  totalNotionalAmount: number;
  valueAtRisk: number;
  initialMarginCollected: number;
  variationMargin: number;
  segregatedFunds: number;
  riskMetrics: RiskMetrics;
}

export interface SECReport {
  reportingEntity: string;
  reportDate: string;
  securityBasedSwaps: number;
  totalNotionalAmount: number;
  netCapitalRequirement: number;
  customerProtectionRule: boolean;
  segregationRequirement: number;
  riskMetrics: RiskMetrics;
}

export interface FERCReport {
  reportingEntity: string;
  reportDate: string;
  marketParticipantId: string;
  electricPowerTransactions: number;
  totalMWh: number;
  averagePrice: number;
  priceVolatility: number;
  marketConcentration: number;
}

export interface RiskMetrics {
  valueAtRisk95: number;
  valueAtRisk99: number;
  expectedShortfall: number;
  maximumDrawdown: number;
  concentrationRisk: ConcentrationRisk;
  totalExposure: number;
  averagePositionSize: number;
}

export interface ConcentrationRisk {
  topCounterpartyConcentration: number;
  topUnderlyingConcentration: number;
  counterpartyCount: number;
  underlyingCount: number;
}

export interface ESGMetrics {
  totalCarbonCreditsIssued: number;
  totalCarbonCreditsRetired: number;
  totalRECsTraded: number;
  corporateOffsetsRetired: number;
  averageVintage: number;
  registryDistribution: Record<string, number>;
  complianceRate: number;
}

export interface ComplianceViolation {
  violationType: 'KYC_EXPIRED' | 'SANCTIONS_VIOLATION' | 'MARGIN_BREACH' | 'POSITION_LIMIT';
  entity: string;
  severity: 'LOW' | 'MEDIUM' | 'HIGH' | 'CRITICAL';
  description: string;
  timestamp: string;
  resolved: boolean;
}

export interface MarketMakingMetrics {
  totalQuotes: number;
  averageSpread: number;
  fillRate: number;
  inventory: number;
  turnover: number;
}

export interface LiquidityMetrics {
  averageBidAskSpread: number;
  marketDepth: number;
  priceImpact: number;
  volatility: number;
}

// EMIR (European Market Infrastructure Regulation) specific types
export interface EMIRReport {
  reportingEntity: string;
  reportDate: string;
  derivativeTransactions: EMIRTransaction[];
  totalNotional: number;
  clearingStatus: 'CLEARED' | 'NOT_CLEARED';
  riskMitigation: EMIRRiskMitigation;
}

export interface EMIRTransaction {
  uniqueTransactionId: string;
  counterparty1: string;
  counterparty2: string;
  assetClass: 'COMMODITY' | 'CREDIT' | 'EQUITY' | 'FX' | 'IR';
  subAssetClass: string;
  notionalAmount: number;
  currency: string;
  maturityDate: string;
  cleared: boolean;
}

export interface EMIRRiskMitigation {
  collateralManagement: boolean;
  disputeResolution: boolean;
  portfolioReconciliation: boolean;
  portfolioCompression: boolean;
}

// MiFID II specific types
export interface MiFIDIIReport {
  reportingEntity: string;
  reportDate: string;
  transactionReports: MiFIDTransaction[];
  bestExecution: BestExecutionMetrics;
  marketMaking: MarketMakingMetrics;
}

export interface MiFIDTransaction {
  transactionId: string;
  instrument: string;
  venue: string;
  price: number;
  quantity: number;
  timestamp: string;
  clientId: string;
  orderType: string;
}

export interface BestExecutionMetrics {
  averageExecutionPrice: number;
  priceImprovement: number;
  fillRate: number;
  averageExecutionTime: number;
}