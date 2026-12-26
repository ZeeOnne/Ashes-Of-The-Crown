import 'dart:ui' show Locale;

/// English UI copy for Ashes of the Crown.
///
/// Every user-facing string is centralized here so additional languages can be
/// introduced later without touching widget code. The application language is
/// fixed to English for this milestone.
abstract final class AppStrings {
  /// The only locale the application currently supports.
  static const Locale english = Locale('en');

  // Title lockup and tagline.
  static const String appTitle = 'Ashes of the Crown';
  static const String titleTop = 'ASHES';
  static const String titleMiddle = 'OF THE';
  static const String titleBottom = 'CROWN';
  static const String tagline = 'A medieval fantasy strategy board game';

  // Main menu actions.
  static const String menuNewGame = 'New Game';
  static const String menuLoadGame = 'Load Game';
  static const String menuMultiplayer = 'Multiplayer';
  static const String menuSettings = 'Settings';
  static const String menuExit = 'Exit';

  // Feedback for actions that are intentionally not part of this milestone.
  static String featureUnavailable(String feature) =>
      '$feature is not available in this milestone.';

  // Game mode selection.
  static const String gameModeTitle = 'Choose how to play';
  static const String modeLocalHotSeat = 'Local Hot-seat';
  static String modeLocalHotSeatDetail(int min, int max) =>
      '$min–$max human rulers share this PC and take turns on the same device.';
  static const String modeOnlineMultiplayer = 'Online Multiplayer';
  static String modeOnlineMultiplayerDetail(int max) =>
      'Host a private game or join a game. Up to $max players.';
  static const String networkingUnavailable =
      'Online networking coming in a future update.';
  static const String networkingUnavailableDetail =
      'Hosting and joining games over the network is not implemented yet.';
  static const String networkingNoticeTitle = 'Direct LAN multiplayer';
  static const String networkingNoticeDetail =
      'This PC plays directly with other PCs on the same local network. '
      'Allow Ashes of the Crown through Windows Firewall when prompted, and '
      'share the LAN address shown in the lobby.';
  static const String joinLobbyTitle = 'Join LAN Lobby';
  static const String joinAddressLabel = 'Host IP address';
  static const String joinAddressHint = '192.168.1.20';
  static const String joinPortLabel = 'Port';
  static const String joinNameLabel = 'Your ruler name';
  static const String joinAction = 'Join Lobby';
  static const String joinConnecting = 'Connecting to host...';
  static const String joinHint =
      'Ask the host for the LAN address shown on their lobby screen. Both PCs '
      'must be on the same reachable local network.';
  static const String lobbyPortLabel = 'Port';
  static const String lobbyConnectionLabel = 'Connection';
  static const String lobbyHostingStatus = 'LAN server online';
  static const String lobbyClientStatus = 'Connected to host';
  static const String lobbyHostingHint =
      'Share this address with other PCs on your local network. Windows '
      'Firewall may ask you to allow Ashes of the Crown the first time.';
  static const String lobbyClientHint =
      'This lobby is controlled by the host. You can choose your own faction '
      'and readiness.';
  static const String lobbyRemovePlayer = 'Remove player';
  static const String lobbyLeaveConfirmBody =
      'Leaving returns you to the main menu. The host keeps the session '
      'running.';
  static const String lobbySessionEndedTitle = 'Session ended';
  static const String lobbyReturnToMenu = 'Return to Main Menu';
  static String gameWaitingForTurn(String playerName) =>
      'Waiting for $playerName to finish their turn.';
  static const String gameSessionEndedTitle = 'Session ended';

  // Multiplayer lobby.
  static const String lobbyTitle = 'Lobby';
  static const String lobbyCreate = 'Create Lobby';
  static const String lobbyNameLabel = 'Lobby name';
  static const String lobbyHostNameLabel = 'Your name';
  static const String lobbyMaxPlayersLabel = 'Maximum players';
  static const String lobbyDifficultyLabel = 'Difficulty';
  static const String lobbySeedLabel = 'World seed';
  static const String lobbyFactionLabel = 'Your faction';
  static const String lobbyHost = 'Host';
  static const String lobbyYou = 'You';
  static const String lobbyPlayers = 'Players';
  static String lobbyPlayerCount(int current, int max) => '$current of $max';
  static const String lobbyEmptySlot = 'Empty slot';
  static const String lobbyNoOtherPlayers = 'No other players have joined yet.';
  static const String lobbyStatusWaiting = 'Waiting';
  static const String lobbyStatusReadyToStart = 'Ready to start';
  static const String lobbyStatusStarted = 'Started';
  static const String lobbyStatusClosed = 'Closed';
  static const String lobbyReady = 'Ready';
  static const String lobbyNotReady = 'Not ready';
  static const String lobbyStartGame = 'Start Game';
  static const String lobbyCloseLobby = 'Close Lobby';
  static const String lobbyLeave = 'Leave';
  static const String lobbyStartDisabled =
      'Start requires 2–8 players, each with a faction and ready.';
  static const String lobbyJoiningUnavailable =
      'Joining a game requires online networking, coming in a future update.';

  // Shared actions.
  static const String actionBack = 'Back';
  static const String actionCancel = 'Cancel';
  static const String actionClose = 'Close';
  static const String actionConfirm = 'Confirm';

  // New Game setup.
  static const String newGameTitle = 'New Game';
  static const String setupKicker = 'CAMPAIGN SETUP';
  static const String setupConfigureTitle = 'Forge the Campaign';
  static const String setupConfigureSubtitle =
      'Choose the difficulty, gather the rival houses, and set the world '
      'seed before the first turn.';
  static const String setupReviewTitle = 'Review the Campaign';
  static const String setupReviewSubtitle =
      'Confirm the realm\'s rulers and beginning before the first turn.';
  static String setupStepOf(int step, int total) => 'Step $step of $total';
  static const String setupConfigureStep = 'Configure';
  static const String setupReviewStep = 'Review';
  static const String setupMainMenu = 'Main Menu';
  static const String setupDifficultyTitle = 'Difficulty';
  static const String setupDifficultyHint =
      'Difficulty is recorded with the campaign; AI opponents and scenario '
      'rules arrive in a later milestone.';
  static const String setupSeedTitle = 'World Seed';
  static const String setupSeedHint =
      'The same seed always generates the same Aetherion and starting '
      'holdings.';
  static const String setupGenerateSeed = 'Generate';
  static const String setupPlayersTitle = 'Rulers & Factions';
  static const String setupPlayersHint =
      'Local hot-seat play for 2 to 8 human rulers. Each ruler must command '
      'a different faction.';
  static String setupPlayerCountLabel(int count) =>
      count == 1 ? '1 Player' : '$count Players';
  static String setupPlayerLabel(int number) => 'Player $number';
  static String setupTurnPosition(int number) => 'Turn $number';
  static const String setupDisplayNameLabel = 'Display name';
  static const String setupFactionLabel = 'Faction';
  static const String setupFactionChoose = 'Choose a faction';
  static const String setupFactionSelected = 'Selected';
  static String setupFactionTakenBy(String holder) => 'Claimed by $holder';
  static const String setupFactionAvailable = 'Available';
  static const String setupFactionDomain = 'Domain';
  static const String setupFactionDoctrine = 'Doctrine';
  static const String setupFactionStrengths = 'Strengths';
  static const String setupFactionWeaknesses = 'Weaknesses';
  static const String setupFactionBalance = 'Balance';
  static const String setupFactionDoctrineNote =
      'Doctrine is recorded at setup but is not yet in effect.';
  static const String setupFactionBalanceNote =
      'Balance ratings are descriptive and never alter starting resources.';
  static const String setupFactionEmblem = 'House emblem';
  static const String setupLocalHuman = 'Local human';
  static String setupDoctrineLabel(String name) => 'Doctrine: $name';
  static const String setupDuplicateFactionError =
      'Each ruler must command a different faction.';
  static String setupFactionTakenError(String factionName, String holder) =>
      '$factionName is already claimed by $holder.';
  static const String setupValidationHeading = 'Before you continue';
  static const String seedRequiredError = 'Enter a world seed or generate one.';
  static String seedInvalidError(int min, int max) =>
      'Seed must be a whole number between $min and $max.';
  static String playerNameRequiredError(int number) =>
      'Enter a display name for Player $number.';
  static const String setupReviewCampaign = 'Review Campaign';
  static const String setupBackToEdit = 'Back to Edit';
  static const String setupStartCampaign = 'Start Campaign';
  static const String setupSummaryTitle = 'Campaign Summary';
  static const String setupSummaryDifficulty = 'Difficulty';
  static const String setupSummarySeed = 'World Seed';
  static const String setupSummaryPlayers = 'Players';
  static const String setupTurnOrderTitle = 'Turn Order';
  static const String setupStartingDomainTitle = 'Starting Domain';
  static const String setupStartingDomainBody =
      'Every ruler begins equally: 100 Crowns, the standard resource stores, '
      'and a level-1 Farm in their seat — 600 CR total economic value.';
  static String setupStartingSeat(String region, String terrain) =>
      'Starting seat: $region · $terrain';
  static const String setupDoctrineNote =
      'Faction doctrines are recorded but not yet in effect; balance ratings '
      'never alter starting resources.';
  static const String setupCountMinHint = 'At least 2 rulers are required.';
  static const String setupCountMaxHint = 'At most 8 rulers can play.';

  // Game screen — header and resources.
  static const String gameKicker = 'ROYAL DOMAIN';
  static String gameRoundLabel(int round) => 'Round $round';
  static String gameTurnOf(int turn, int count) => 'Turn $turn of $count';
  static const String gameActiveTurn = 'Active turn';
  static const String gameTreasury = 'Treasury';
  static const String gameEndTurn = 'End Turn';
  static const String gameEndTurnResolve = 'End Turn & Resolve';
  static String gameNextPlayer(String name) => 'Next: $name';
  static String gameClosesRound(int round) => 'Resolves Round $round';
  static const String gameLeave = 'Leave';
  static const String gameLeaveTitle = 'Abandon Campaign?';
  static const String gameLeaveBody =
      'Return to the main menu? This campaign has no save, so all progress '
      'will be lost.';
  static const String gameLeaveConfirm = 'Abandon';
  static const String gameStay = 'Stay';
  static String gameResolvedRound(int round) => 'Round $round resolved';
  static String gameRoundAdvances(int round) => 'Continue to Round $round';
  static const String gameCanAfford = 'Upkeep covered';
  static const String gameMaintenanceWarning = 'Upkeep shortfall projected';
  static const String gamePerCycle = 'per cycle';
  static String gameUpkeepShortfallDetail(String shortfall) =>
      'Upkeep exceeds what your stores can cover: missing $shortfall. At the '
      'end of the round the crown will seize and sell buildings for half their '
      'value until upkeep can be paid.';
  static const String gameProjectionNote =
      'Assumes no new construction; market income is added after upkeep.';
  static const String gameNetNoChange = 'No change';

  // Game screen — panels.
  static const String gameDomainTitle = 'Domain';
  static const String gameDomainLedgerTitle = 'Domain Ledger';
  static const String gameRegionsLabel = 'Regions';
  static const String gameSettlementsLabel = 'Settlements';
  static const String gameBuildingsLabel = 'Buildings';
  static const String gameDevelopmentLabel = 'Development';
  static const String gameDefenceLabel = 'Defence';
  static const String gameResearchLabel = 'Research';
  static const String gameAssetValueLabel = 'Asset value';
  static const String gameTotalValueLabel = 'Total value';
  static const String gameRegionYieldLabel = 'Regional yield';
  static const String gameRegionYieldNote =
      'Regional yields are shown for planning and are not yet added to '
      'production.';
  static const String gameStatisticsTitle = 'Domain Statistics';
  static String gameSeatLine(String seat) => 'Seat: $seat';
  static String gameCostLine(String cost) => 'Cost: $cost';
  static const String gameSettlementTitle = 'Settlement';
  static const String gameStandingBuildings = 'Standing Buildings';
  static const String gameAvailableBuildings = 'Available to Construct';
  static const String gameNoSettlements = 'Your domain holds no settlements.';
  static const String gameNoBuildingsHere =
      'No buildings stand here yet. Build one to develop this settlement.';
  static const String gameMaxLevelReached =
      'Maximum development level reached.';
  static const String gameInspect = 'Inspect';
  static const String gameClose = 'Close';
  static const String gameConstruct = 'Construct';
  static const String gameUpgrade = 'Upgrade';
  static String gameUpgradeTo(int level) => 'Upgrade to Lv $level';
  static String gameLevelOf(int level, int max) => 'Level $level of $max';
  static const String gameEconomyTitle = 'Production & Upkeep';

  // Settlement management screen.
  static const String gameManageSettlement = 'Manage Settlement';
  static const String gameConstructionLedger = 'Construction Ledger';
  static const String gameReviewDetails = 'Review Details';
  static const String gameSettlementNotOwned =
      'This settlement is not owned by the active ruler.';
  static const String gameEconomyNextCycle = 'Next economic cycle';
  static const String gameProductionTitle = 'Production';
  static const String gameUpkeepTitle = 'Upkeep';
  static const String gameIncomeTitle = 'Market income';
  static const String gameNetTitle = 'Net per cycle';
  static const String gameProjectedTreasury = 'Projected treasury';
  static const String gameNoProduction = 'No production';
  static const String gameNoUpkeep = 'No upkeep';
  static const String gameNoIncome = 'No market income';
  static const String gameTurnOrderTitle = 'Turn Order';
  static const String gameActiveLabel = 'ACTIVE';
  static const String gameYouLabel = 'Viewing';

  // Building inspection and confirmation dialogs.
  static const String dialogBuildingDetails = 'Building Ledger';
  static const String dialogNotBuilt = 'Not yet built';
  static const String dialogCurrentEffects = 'Current standing';
  static const String dialogDevelopmentPath = 'Development path';
  static const String dialogNextStep = 'Next step';
  static const String dialogCostTitle = 'Cost';
  static const String dialogRequirementsTitle = 'Requirements';
  static const String dialogNoRequirements = 'No special requirements.';
  static const String dialogEffectsTitle = 'Effects at this level';
  static const String dialogAfterAction = 'After construction';
  static const String dialogHoldingsAfter = 'Holdings after';
  static const String dialogShortfallLabel = 'short';
  static const String dialogRequirementMet = 'Met';
  static const String dialogRequirementMissing = 'Not met';
  static const String dialogRequirementNone = 'None';
  static const String dialogAffordable = 'Your stores cover this cost.';
  static String dialogLevel(int level) => 'Level $level';
  static String dialogLevelOf(int level, int maxLevel) =>
      'Level $level of $maxLevel';
  static String dialogProceedConstruct = 'Construct';
  static const String dialogCancel = 'Cancel';
  static String dialogProceedUpgrade(int level) => 'Upgrade to Level $level';
  static const String dialogSettlementDevelopment =
      'Settlement development level';
  static const String dialogEffectsNote =
      'Production, upkeep, and income take effect in the next economic cycle.';
  static String dialogConfirmConstruct(String building) =>
      'Construct $building?';
  static String dialogConfirmUpgrade(String building, int level) =>
      'Upgrade $building to Level $level?';

  // Economic report dialog.
  static String economicReportTitle(int round) => 'Round $round Complete';
  static String economicReportSubtitle(int nextRound, String nextPlayer) =>
      'The ledgers close. Round $nextRound begins with $nextPlayer.';
  static const String economicReportProduction = 'Production';
  static const String economicReportUpkeep = 'Upkeep paid';
  static const String economicReportIncome = 'Market income';
  static const String economicReportTreasury = 'Treasury';
  static const String economicReportNet = 'Net change';
  static const String economicReportCrisisHeadline = 'Maintenance crisis';
  static String economicReportCrisisBody(String shortfall) =>
      'Upkeep could not be paid in full (missing $shortfall). The crown '
      'seized and sold the following holdings:';
  static String economicReportLiquidation(
    String building,
    String settlement,
    int proceeds,
  ) => '$building in $settlement — sold for $proceeds Crown';
  static const String economicReportSolventNote =
      'All upkeep was paid in full. No holdings were seized.';
  static const String economicReportResourcesAfter =
      'Resources after the cycle';

  // Footer.
  static const String versionLabel = 'Version';

  // Diplomacy screen.
  static const String diplomacyTitle = 'Diplomacy';
  static const String diplomacyKicker = 'FOREIGN RELATIONS';
  static const String diplomacyRelationships = 'Relationships';
  static const String diplomacyActiveTreaties = 'Active Treaties';
  static const String diplomacyIncomingProposals = 'Incoming Proposals';
  static const String diplomacyOutgoingProposals = 'Outgoing Proposals';
  static const String diplomacyTreatyHistory = 'Treaty History';
  static const String diplomacyNoRelations = 'No other rulers to relate to.';
  static const String diplomacyNoTreaties = 'No active treaties.';
  static const String diplomacyNoIncoming = 'No incoming proposals.';
  static const String diplomacyNoOutgoing = 'No outgoing proposals.';
  static const String diplomacyNoHistory = 'No diplomatic history yet.';
  static const String diplomacyNeutral = 'Neutral';
  static const String diplomacyFriendly = 'Friendly';
  static const String diplomacyAllied = 'Allied';
  static const String diplomacyHostile = 'Hostile';
  static String diplomacyReputation(int value) => 'Reputation: $value';
  static const String diplomacyAlliance = 'Alliance';
  static const String diplomacyNonAggressionPact = 'Non-Aggression Pact';
  static const String diplomacyTradeAgreement = 'Trade Agreement';
  static const String diplomacyTribute = 'Tribute';
  static const String diplomacyVassalage = 'Vassalage';
  static String diplomacyDuration(int turns) => '$turns turns';
  static String diplomacyExpires(int turn) => 'Expires: turn $turn';
  static String diplomacyProposedBy(String name) => 'Proposed by $name';
  static String diplomacyProposedTo(String name) => 'Proposed to $name';
  static const String diplomacyAccept = 'Accept';
  static const String diplomacyReject = 'Reject';
  static const String diplomacyWithdraw = 'Withdraw';
  static const String diplomacyTerminate = 'Terminate';
  static const String diplomacyNewProposal = 'New Proposal';
  static const String diplomacySelectTarget = 'Choose a ruler';
  static const String diplomacyProposalTo = 'Propose agreement to';
  static const String diplomacyAgreementType = 'Agreement type';
  static const String diplomacyDurationLabel = 'Duration (turns)';
  static const String diplomacyResourceLabel = 'Resource';
  static const String diplomacyAmountLabel = 'Amount per turn';
  static const String diplomacySendProposal = 'Send Proposal';
  static String diplomacyCannotAfford(String name) =>
      '$name cannot afford this agreement.';
  static const String diplomacyNotYourTurn = 'It is not your turn.';
  static const String diplomacyAlreadyPending =
      'A proposal of this type is already pending.';
  static const String diplomacyProposalExpired = 'This proposal has expired.';
  static const String diplomacyOnlyReceiver =
      'Only the receiving ruler may accept or reject.';
  static const String diplomacyOnlyProposer =
      'Only the proposing ruler may withdraw.';
  static const String diplomacyOnlySignatory =
      'Only a signatory may terminate.';
  static const String diplomacyVassalOneOverlord =
      'A vassal may have only one overlord.';
  static const String diplomacyNoSelfProposal =
      'You cannot propose to yourself.';
  static String diplomacyTreatyBroken(String type) =>
      'The $type was broken; diplomatic reputation suffered.';
  static const String diplomacyViewHistory = 'View history';

  // Politics screen.
  static const String politicsTitle = 'Politics';
  static const String politicsKicker = 'THE COUNCIL & THE CROWN';
  static const String politicsOverview = 'Overview';
  static const String politicsCouncil = 'Council & Estates';
  static const String politicsClaims = 'Crown Claims';
  static const String politicsProposals = 'Political Proposals';
  static const String politicsRestoration = 'Restoration of the Crown';

  static const String politicsLegitimacy = 'Legitimacy';
  static const String politicsInfluence = 'Influence';
  static const String politicsLegitimacySubtitle =
      'Recognized standing and right to rule.';
  static const String politicsInfluenceSubtitle =
      'Spendable political currency for claims, recognition, and proposals.';
  static const String politicsClaimant = 'Current Claimant';
  static const String politicsNoClaimant = 'No active claim to the Crown.';
  static const String politicsRecognition = 'Recognition';
  static const String politicsRecognizedBy = 'Recognized by';
  static const String politicsCouncilSupport = 'Council Support';
  static const String politicsRestorationEligible = 'Restoration Eligible';
  static const String politicsRestorationNotEligible =
      'Restoration not yet eligible.';
  static const String politicsNoProposals = 'No political proposals.';
  static const String politicsNoClaims = 'No claims to the Crown.';
  static const String politicsNoHistory = 'No political history yet.';
  static const String politicsNoEstates = 'No council estates.';
  static const String politicsRestorationComplete =
      'The Crown has been restored.';
  static const String politicsActionInProgress = 'Action in progress...';
  static const String politicsDuplicateSubmission =
      'A political action is already being processed.';
  static const String politicsNotYourTurn = 'It is not your turn.';
  static const String politicsUnauthorizedGuest =
      'Guests cannot issue political actions.';

  // Claim actions.
  static const String politicsEstablishClaim = 'Establish Claim';
  static const String politicsStrengthenClaim = 'Strengthen Claim';
  static const String politicsChallengeClaim = 'Challenge Claim';
  static const String politicsWithdrawClaim = 'Withdraw Claim';
  static const String politicsSupportClaimant = 'Support Claimant';
  static const String politicsRecognizeClaimant = 'Recognize Claimant';
  static const String politicsClaimType = 'Claim Type';
  static const String politicsClaimTypeDynastic = 'Dynastic';
  static const String politicsClaimTypePoliticalRecognition =
      'Political Recognition';
  static const String politicsClaimTypeRegionalSupport = 'Regional Support';
  static const String politicsClaimTypeCouncilEndorsement =
      'Council Endorsement';
  static const String politicsClaimTypeMajorAchievement = 'Major Achievement';
  static const String politicsClaimStage = 'Stage';
  static const String politicsClaimStrength = 'Strength';
  static const String politicsClaimSupporters = 'Supporters';
  static const String politicsClaimChallengers = 'Challengers';
  static const String politicsClaimEstablishedTurn = 'Established';
  static const String politicsClaimRequirements = 'Requirements';
  static const String politicsClaimCost = 'Cost';
  static const String politicsInfluenceCost = '{cost} Influence';
  static const String politicsInsufficientInfluence =
      'Not enough Influence to perform this action.';
  static const String politicsInsufficientLegitimacy =
      'Your legitimacy is too low for this action.';
  static const String politicsClaimAlreadyActive =
      'You already have an active claim. Withdraw it first.';

  // Council / estates.
  static const String politicsEstateSatisfaction = 'Satisfaction';
  static const String politicsEstateInfluence = 'Influence';
  static const String politicsEstateSupport = 'Support';
  static const String politicsEstatePosition = 'Position';
  static const String politicsEstateGrievances = 'Grievances';
  static const String politicsNegotiateEstate = 'Negotiate';
  static const String politicsNegotiationConcession = 'Concession';
  static const String politicsConcessionHint = 'Offer a concession...';
  static const String politicsEstateNeutral = 'Neutral';
  static const String politicsEstateSupportive = 'Supportive';
  static const String politicsEstateHostile = 'Hostile';

  // Proposals.
  static const String politicsNewProposal = 'New Proposal';
  static const String politicsProposalTo = 'Propose to';
  static const String politicsProposalType = 'Proposal Type';
  static const String politicsProposalStatus = 'Status';
  static const String politicsProposalCreated = 'Created';
  static String politicsProposalExpires(int turn) => 'Expires: turn $turn';
  static const String politicsProposalTerms = 'Terms';
  static const String politicsProposalCost = 'Cost';
  static const String politicsPending = 'Pending';
  static const String politicsAccepted = 'Accepted';
  static const String politicsRejected = 'Rejected';
  static const String politicsWithdrawn = 'Withdrawn';
  static const String politicsExpired = 'Expired';
  static const String politicsAccept = 'Accept';
  static const String politicsReject = 'Reject';
  static const String politicsWithdraw = 'Withdraw';
  static const String politicsProposalHistory = 'Proposal History';
  static const String politicsNoProposalHistory = 'No proposal history yet.';
  static const String politicsProposalTypeRecognition = 'Recognition';
  static const String politicsProposalTypeCouncilSupport = 'Council Support';
  static const String politicsProposalTypeConcession = 'Concession';
  static const String politicsProposalTypeSuccessionAgreement =
      'Succession Agreement';
  static const String politicsProposalTypeConstitutionalSettlement =
      'Constitutional Settlement';
  static const String politicsProposalTypeCoronation = 'Coronation';
  static const String politicsInfluenceOffered = 'Influence Offered';
  static const String politicsInfluenceGranted = 'Influence Granted';
  static const String politicsCommitment = 'Commitment';
  static const String politicsSettlement = 'Settlement';
  static const String politicsSupportingClaimant = 'Supporting Claimant';
  static const String politicsYieldingClaimant = 'Yielding Claimant';
  static const String politicsSuccessionTerms = 'Terms';
  static const String politicsConcessionTarget = 'Concession Target';
  static const String politicsEstateTarget = 'Estate';
  static const String politicsSendProposal = 'Send Proposal';

  // Restoration.
  static const String politicsBeginRestoration = 'Begin Restoration';
  static const String politicsRestoreTheCrown = 'Restore the Crown';
  static const String politicsRestorationStage = 'Stage';
  static const String politicsRestorationBegan = 'Restoration Begun';
  static const String politicsRestorationAdvanced = 'Restoration Advanced';
  static const String politicsRestorationCompleted = 'Restoration Completed';
  static const String politicsRestorationNotBegun = 'Restoration not begun.';
  static const String politicsLegitimacyRequirement = 'Legitimacy';
  static const String politicsCouncilEndorsementRequirement =
      'Council Endorsement';
  static const String politicsRecognitionsRequirement = 'Recognitions';
  static const String politicsKeyRegionsRequirement = 'Key Regions';
  static const String politicsPoliticalObjectivesRequirement =
      'Political Objectives';
  static const String politicsConditionMet = 'Met';
  static const String politicsConditionNotMet = 'Not Met';
  static const String politicsProgress = 'Progress';
  static const String politicsRestorationCost = 'Restoration Cost';
  static const String politicsRestorationEligibility = 'Eligibility';
  static const String politicsEndorseRestoration = 'Endorse Restoration';
  static const String politicsRecognizeRestoration = 'Recognize Restoration';
  static const String politicsSecureRegion = 'Secure Region';
  static const String politicsCompleteObjective = 'Complete Objective';
  static const String politicsCrownRestored = 'The Crown is restored!';
  static const String politicsRestorationAlreadyCompleted =
      'The Crown has already been restored in this game.';

  // Events.
  static const String politicsPoliticalHistory = 'Political History';
  static const String politicsEventTurn = 'Turn';
}
