import { BigInt, BigDecimal, Bytes, log } from "@graphprotocol/graph-ts";
import {
  CfDEngine,
  CfDCreated,
  MarkToMarketExecuted,
  MarginCallIssued,
  PositionLiquidated,
  PositionSettled,
  PriceUpdated
} from "../generated/CfDEngine/CfDEngine";
import {
  CfDContract,
  MarginAccount,
  PriceUpdate,
  Settlement,
  Liquidation,
  DailyMetrics,
  ISO20022Event,
  GlobalStats
} from "../generated/schema";

// Utility functions
function toBigDecimal(value: BigInt, decimals: i32 = 18): BigDecimal {
  return value.toBigDecimal().div(BigInt.fromI32(10).pow(decimals as u8).toBigDecimal());
}

function getCfDTypeString(cfDType: i32): string {
  if (cfDType == 0) return "POWER_FORWARD";
  if (cfDType == 1) return "POWER_SWAP"; 
  if (cfDType == 2) return "CARBON_FORWARD";
  if (cfDType == 3) return "REC_FORWARD";
  if (cfDType == 4) return "WEATHER_DERIVATIVE";
  return "UNKNOWN";
}

function getPositionStatusString(status: i32): string {
  if (status == 0) return "ACTIVE";
  if (status == 1) return "MARGIN_CALL";
  if (status == 2) return "LIQUIDATED"; 
  if (status == 3) return "SETTLED";
  return "UNKNOWN";
}

export function handleCfDCreated(event: CfDCreated): void {
  log.info("CfD Contract Created: tokenId={}, underlying={}, long={}, short={}", [
    event.params.tokenId.toString(),
    event.params.underlying.toString(),
    event.params.longParty.toHexString(),
    event.params.shortParty.toHexString()
  ]);

  // Load contract from chain
  let contract = CfDEngine.bind(event.address);
  let contractData = contract.cfDContracts(event.params.tokenId);
  
  // Create CfD Contract entity
  let cfD = new CfDContract(event.params.tokenId.toString());
  cfD.cfDType = getCfDTypeString(contractData.value0);
  cfD.underlying = event.params.underlying.toString();
  cfD.strikePrice = toBigDecimal(event.params.strikePrice);
  cfD.notional = event.params.notional;
  cfD.longParty = event.params.longParty;
  cfD.shortParty = event.params.shortParty;
  cfD.initialMargin = toBigDecimal(contractData.value6);
  cfD.maintenanceMargin = toBigDecimal(contractData.value7);
  cfD.mtmValue = toBigDecimal(contractData.value8);
  cfD.status = getPositionStatusString(contractData.value9);
  cfD.maturityDate = contractData.value10;
  cfD.createdAt = event.block.timestamp;
  cfD.updatedAt = event.block.timestamp;
  cfD.save();

  // Create margin accounts for both parties
  let longMarginAccount = new MarginAccount(
    event.params.tokenId.toString() + "-" + event.params.longParty.toHexString()
  );
  longMarginAccount.cfDContract = event.params.tokenId.toString();
  longMarginAccount.party = event.params.longParty;
  longMarginAccount.initialDeposit = toBigDecimal(contractData.value6);
  longMarginAccount.variationMargin = BigDecimal.zero();
  longMarginAccount.unrealizedPnL = BigDecimal.zero();
  longMarginAccount.marginCallAmount = BigDecimal.zero();
  longMarginAccount.marginCallActive = false;
  longMarginAccount.marginCallDeadline = BigInt.zero();
  longMarginAccount.lastUpdate = event.block.timestamp;
  longMarginAccount.save();

  let shortMarginAccount = new MarginAccount(
    event.params.tokenId.toString() + "-" + event.params.shortParty.toHexString()
  );
  shortMarginAccount.cfDContract = event.params.tokenId.toString();
  shortMarginAccount.party = event.params.shortParty;
  shortMarginAccount.initialDeposit = toBigDecimal(contractData.value6);
  shortMarginAccount.variationMargin = BigDecimal.zero();
  shortMarginAccount.unrealizedPnL = BigDecimal.zero();
  shortMarginAccount.marginCallAmount = BigDecimal.zero();
  shortMarginAccount.marginCallActive = false;
  shortMarginAccount.marginCallDeadline = BigInt.zero();
  shortMarginAccount.lastUpdate = event.block.timestamp;
  shortMarginAccount.save();

  // Update global statistics
  updateGlobalStats(event.block.timestamp);
  
  // Create daily metrics entry
  updateDailyMetrics(event.block.timestamp, "CONTRACT_CREATED", toBigDecimal(event.params.notional));

  // Generate ISO 20022 event for regulatory reporting
  createISO20022Event(
    event,
    "pacs.008", // Payment initiation
    "CONTRACT_CREATED",
    event.params.tokenId.toString(),
    event.params.longParty.toHexString(),
    event.params.shortParty.toHexString(),
    toBigDecimal(event.params.notional),
    "USD" // Assuming USD-denominated contracts
  );
}

export function handleMarkToMarket(event: MarkToMarketExecuted): void {
  log.info("Mark to Market: tokenId={}, longMTM={}, shortMTM={}", [
    event.params.tokenId.toString(),
    event.params.longMTM.toString(),
    event.params.shortMTM.toString()
  ]);

  // Update CfD contract MTM value
  let cfD = CfDContract.load(event.params.tokenId.toString());
  if (cfD != null) {
    cfD.mtmValue = toBigDecimal(event.params.longMTM); // Long party perspective
    cfD.updatedAt = event.block.timestamp;
    cfD.save();

    // Update margin accounts
    let longMarginAccount = MarginAccount.load(
      event.params.tokenId.toString() + "-" + cfD.longParty.toHexString()
    );
    if (longMarginAccount != null) {
      longMarginAccount.unrealizedPnL = toBigDecimal(event.params.longMTM);
      longMarginAccount.lastUpdate = event.block.timestamp;
      longMarginAccount.save();
    }

    let shortMarginAccount = MarginAccount.load(
      event.params.tokenId.toString() + "-" + cfD.shortParty.toHexString()
    );
    if (shortMarginAccount != null) {
      shortMarginAccount.unrealizedPnL = toBigDecimal(event.params.shortMTM);
      shortMarginAccount.lastUpdate = event.block.timestamp;
      shortMarginAccount.save();
    }
  }

  // Generate ISO 20022 event
  createISO20022Event(
    event,
    "camt.054", // Bank-to-customer debit/credit notification
    "MARK_TO_MARKET",
    event.params.tokenId.toString(),
    "",
    "",
    toBigDecimal(event.params.longMTM),
    "USD"
  );
}

export function handleMarginCall(event: MarginCallIssued): void {
  log.info("Margin Call Issued: tokenId={}, party={}, required={}", [
    event.params.tokenId.toString(),
    event.params.party.toHexString(),
    event.params.requiredAmount.toString()
  ]);

  // Update margin account
  let marginAccount = MarginAccount.load(
    event.params.tokenId.toString() + "-" + event.params.party.toHexString()
  );
  if (marginAccount != null) {
    marginAccount.marginCallAmount = toBigDecimal(event.params.requiredAmount);
    marginAccount.marginCallActive = true;
    marginAccount.marginCallDeadline = event.params.deadline;
    marginAccount.lastUpdate = event.block.timestamp;
    marginAccount.save();
  }

  // Update CfD contract status
  let cfD = CfDContract.load(event.params.tokenId.toString());
  if (cfD != null) {
    cfD.status = "MARGIN_CALL";
    cfD.updatedAt = event.block.timestamp;
    cfD.save();
  }

  // Update daily metrics
  updateDailyMetrics(event.block.timestamp, "MARGIN_CALL", BigDecimal.zero());

  // Generate ISO 20022 event
  createISO20022Event(
    event,
    "camt.056", // Cancellation request
    "MARGIN_CALL",
    event.params.tokenId.toString(),
    event.params.party.toHexString(),
    "",
    toBigDecimal(event.params.requiredAmount),
    "USD"
  );
}

export function handleLiquidation(event: PositionLiquidated): void {
  log.info("Position Liquidated: tokenId={}, party={}, penalty={}", [
    event.params.tokenId.toString(),
    event.params.liquidatedParty.toHexString(),
    event.params.penaltyFee.toString()
  ]);

  // Create liquidation entity
  let liquidation = new Liquidation(
    event.params.tokenId.toString() + "-" + 
    event.params.liquidatedParty.toHexString() + "-" +
    event.block.timestamp.toString()
  );
  liquidation.cfDContract = event.params.tokenId.toString();
  liquidation.liquidatedParty = event.params.liquidatedParty;
  liquidation.liquidator = event.transaction.from; // Assuming liquidator is tx sender
  liquidation.penaltyFee = toBigDecimal(event.params.penaltyFee);
  liquidation.timestamp = event.block.timestamp;
  liquidation.reason = "INSUFFICIENT_MARGIN";
  liquidation.save();

  // Update CfD contract status
  let cfD = CfDContract.load(event.params.tokenId.toString());
  if (cfD != null) {
    cfD.status = "LIQUIDATED";
    cfD.updatedAt = event.block.timestamp;
    cfD.save();
  }

  // Update daily metrics
  updateDailyMetrics(event.block.timestamp, "LIQUIDATION", toBigDecimal(event.params.penaltyFee));

  // Generate ISO 20022 event
  createISO20022Event(
    event,
    "pacs.004", // Payment return
    "LIQUIDATION",
    event.params.tokenId.toString(),
    event.params.liquidatedParty.toHexString(),
    "",
    toBigDecimal(event.params.penaltyFee),
    "USD"
  );
}

export function handleSettlement(event: PositionSettled): void {
  log.info("Position Settled: tokenId={}, finalPnL={}", [
    event.params.tokenId.toString(),
    event.params.finalPnL.toString()
  ]);

  // Create settlement entity
  let settlement = new Settlement(
    event.params.tokenId.toString() + "-" + event.block.timestamp.toString()
  );
  settlement.cfDContract = event.params.tokenId.toString();
  settlement.settlementPrice = toBigDecimal(event.params.settlementPrice);
  settlement.longPnL = toBigDecimal(event.params.finalPnL);
  settlement.shortPnL = toBigDecimal(event.params.finalPnL.neg());
  settlement.timestamp = event.block.timestamp;
  settlement.blockNumber = event.block.number;
  settlement.save();

  // Update CfD contract status
  let cfD = CfDContract.load(event.params.tokenId.toString());
  if (cfD != null) {
    cfD.status = "SETTLED";
    cfD.updatedAt = event.block.timestamp;
    cfD.save();
  }

  // Update daily metrics
  updateDailyMetrics(event.block.timestamp, "SETTLEMENT", toBigDecimal(event.params.finalPnL.abs()));

  // Generate ISO 20022 event
  createISO20022Event(
    event,
    "pacs.008", // Payment initiation
    "SETTLEMENT",
    event.params.tokenId.toString(),
    event.params.longParty.toHexString(),
    event.params.shortParty.toHexString(),
    toBigDecimal(event.params.finalPnL.abs()),
    "USD"
  );
}

export function handlePriceUpdate(event: PriceUpdated): void {
  log.info("Price Updated: underlying={}, price={}", [
    event.params.underlying.toString(),
    event.params.price.toString()
  ]);

  // Create price update entity
  let priceUpdate = new PriceUpdate(
    event.params.underlying.toString() + "-" + event.block.timestamp.toString()
  );
  priceUpdate.underlying = event.params.underlying.toString();
  priceUpdate.price = toBigDecimal(event.params.price);
  priceUpdate.timestamp = event.block.timestamp;
  priceUpdate.oracle = event.params.oracle;
  priceUpdate.blockNumber = event.block.number;
  priceUpdate.source = "CHAINLINK"; // Default source
  priceUpdate.save();
}

// Helper functions
function updateDailyMetrics(timestamp: BigInt, eventType: string, amount: BigDecimal): void {
  let dayId = (timestamp.toI32() / 86400).toString();
  let metrics = DailyMetrics.load(dayId);
  
  if (metrics == null) {
    metrics = new DailyMetrics(dayId);
    metrics.date = new Date(timestamp.toI32() * 1000).toISOString().split('T')[0];
    metrics.totalTradingVolume = BigDecimal.zero();
    metrics.totalNotionalValue = BigDecimal.zero();
    metrics.averageStrikePrice = BigDecimal.zero();
    metrics.totalMarginCalls = 0;
    metrics.totalLiquidations = 0;
    metrics.totalSettlements = 0;
    metrics.newPositionsCreated = 0;
    metrics.activePositions = 0;
    metrics.carbonCreditsTraded = BigDecimal.zero();
    metrics.carbonCreditsRetired = BigDecimal.zero();
    metrics.offsetBundlesCreated = 0;
    metrics.totalDeposits = BigDecimal.zero();
    metrics.totalWithdrawals = BigDecimal.zero();
    metrics.vaultUtilization = BigDecimal.zero();
  }

  if (eventType == "CONTRACT_CREATED") {
    metrics.newPositionsCreated += 1;
    metrics.totalNotionalValue = metrics.totalNotionalValue.plus(amount);
  } else if (eventType == "MARGIN_CALL") {
    metrics.totalMarginCalls += 1;
  } else if (eventType == "LIQUIDATION") {
    metrics.totalLiquidations += 1;
  } else if (eventType == "SETTLEMENT") {
    metrics.totalSettlements += 1;
    metrics.totalTradingVolume = metrics.totalTradingVolume.plus(amount);
  }

  metrics.save();
}

function updateGlobalStats(timestamp: BigInt): void {
  let stats = GlobalStats.load("GLOBAL_STATS");
  if (stats == null) {
    stats = new GlobalStats("GLOBAL_STATS");
    stats.totalCfDContracts = 0;
    stats.totalActivePositions = 0;
    stats.totalNotionalValue = BigDecimal.zero();
    stats.totalMarginLocked = BigDecimal.zero();
    stats.totalCarbonCreditsIssued = BigDecimal.zero();
    stats.totalCarbonCreditsRetired = BigDecimal.zero();
    stats.totalRECsIssued = BigDecimal.zero();
    stats.totalUsers = 0;
    stats.averagePositionSize = BigDecimal.zero();
    stats.systemUtilization = BigDecimal.zero();
  }

  stats.totalCfDContracts += 1;
  stats.totalActivePositions += 1;
  stats.lastUpdate = timestamp;
  stats.save();
}

function createISO20022Event(
  event: ethereum.Event,
  messageType: string,
  eventType: string,
  contractId: string,
  counterpartyA: string,
  counterpartyB: string,
  amount: BigDecimal,
  currency: string
): void {
  let iso20022Event = new ISO20022Event(
    event.transaction.hash.toHexString() + "-" + 
    event.logIndex.toString() + "-" + 
    messageType
  );
  
  iso20022Event.messageType = messageType;
  iso20022Event.eventType = eventType;
  iso20022Event.contractId = contractId;
  iso20022Event.counterpartyA = counterpartyA;
  iso20022Event.counterpartyB = counterpartyB;
  iso20022Event.notionalAmount = amount;
  iso20022Event.currency = currency;
  iso20022Event.eventTimestamp = event.block.timestamp;
  iso20022Event.reportingTimestamp = event.block.timestamp;
  iso20022Event.regulatoryReportingCode = "DERIVATIVES_TRADE";
  iso20022Event.jurisdictionCode = "US";
  iso20022Event.reportingEntity = "DIGITAL_GIANT_DOMAINS";
  iso20022Event.messageStatus = "PENDING";
  
  // Create event payload
  iso20022Event.eventData = `{
    "txHash": "${event.transaction.hash.toHexString()}",
    "blockNumber": ${event.block.number.toString()},
    "eventType": "${eventType}",
    "contractId": "${contractId}",
    "amount": "${amount.toString()}",
    "currency": "${currency}",
    "timestamp": "${event.block.timestamp.toString()}"
  }`;
  
  iso20022Event.save();
}