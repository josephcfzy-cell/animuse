#!/usr/bin/env python3
"""Local-only Apple acceptance. No network, API credentials, CI upload or provisioning changes."""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from uuid import uuid4

ROOT = Path(__file__).resolve().parents[1]
SCHEME = "AnimuseAcceptance"
HOST = "AnimuseNativeTests/NativeAcceptanceTests/"
UI = "AnimuseUITests/StudioAcceptanceUITests/"
TESTS = (
    HOST + "testReviewedEditsPersistAndRenderInMetal",
    HOST + "testEditableLiquidOperationsHaveExpectedMetalPixels",
    HOST + "testNativeTrackingBakesActualVisualDisplacement",
    HOST + "testEXRAndTaggedPNGSequenceRoundTrip",
    HOST + "testPointGroupAndStillPNGUseExactFrame",
    HOST + "testMP4AndThreeCutReelDecodeWithAudioGaps",
    UI + "testReviewCancelApplyUndoRedoAndReopenExposure",
    UI + "testEXRRequestMustWaitForConsentAndCanCancel",
)
PRODUCTION = tuple(
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/" + test
    for test in (
        "testThirtySecondVoicedNovelProducesVerifiedDelivery",
        "testListenerReactionWritesOnlyTheNamedHead",
        "testActorAngleCutUsesOneEditableDrawingAcrossShutter",
        "testContinuousStoryTurnBuildsEditableBridgeAcrossExposure",
        "testPairedWalkingViewsMatchToesAtTheirOwnScale",
        "testSpeakingRearTurnKeepsOnePropAndFollowsTheSameMouthClock",
        "testSpeakingArtKeepsMouthAndFaceRegistrationDuringCleanup",
        "testWholePoseCorrectionPreservesKeysPaintAndBindReference",
        "testStoryDepthRackPreservesActorRegistration",
        "testMultiLocationRacksKeepEditableForegroundCutoutsRegistered",
        "testRackFromForegroundToBackgroundUsesTheActualSceneryPlane",
        "testNamedRackSelectsTheRequestedSheetsAndCarriesOpening",
        "testTimedCameraAndRackFocusShareTheSameShot",
        "testShotMotionRetakePreservesNonlinearCurvesOutsideCut",
        "testRetakeCanSetAnExactPoseWithAuthoredTiming",
        "testWorldIKRetakeReachesExactCanvasPointAndRestoresBothAxes",
        "testHeldDrawingRetakeSurvivesReopenUndoAndRedoWithoutTouchingMouth",
        "testMotionReadbackRequiresTheIntendedJointAndStableFeet",
        "testRetakePreservesMeasuredHandContact",
        "testDecodedPictureAuditFlagsDetailedFlashWithinShot",
        "testSeriesContinuityRestoresOldAssetsAndRejectsReopenedThreads",
    )
) + (
    "AnimuseNativeTests/ArtStudioPreviewTests/testFullNativeCanvasAndDistinctUnscaledDetailWindows",
    "AnimuseNativeTests/ArtStudioPreviewTests/testNativeMetalFogPreservesTransparentFirstStopAndMarkOpacity",
    "AnimuseNativeTests/StoryReviewPolicyTests/testSceneCleanupKeepsGradientTargetsAndRequiresVisibleFocusForeground",
    "AnimuseNativeTests/StoryReviewPolicyTests/testReasoningUsesProviderSettingsWithoutAnAppOutputCap",
    "AnimuseNativeTests/StoryReviewPolicyTests/testAnthropicUsesAdvertisedModelOutputAndEffort",
    "AnimuseNativeTests/StoryReviewPolicyTests/testServiceProfilesRetainLegacySettingsAndSeparateCredentialSlots",
    "AnimuseNativeTests/ChatAttachmentAcceptanceTests/testMohoAttachmentCanStageAnEditableFilmActor",
    "AnimuseNativeTests/VectorAuthoringAcceptanceTests/testCompatibleRedrawRetainsRigidBindingAndSmartCorrectives",
    "AnimuseNativeTests/VectorAuthoringAcceptanceTests/testOrderedRedrawKeepsSmoothWeightsInkAndHistoricalPoses",
    "AnimuseNativeTests/VectorAuthoringAcceptanceTests/testCrossTopologyRedrawKeepsPaintedSkinGridAndHistoricalKeys",
    "AnimuseNativeTests/PerspectiveTurnAcceptanceTests/testMovingTurnKeepsAnExplicitSubframeContactSample",
    "AnimuseNativeTests/VectorAuthoringAcceptanceTests/testTransferPaintBetweenDifferentBindSpaceGrids",
    "AnimuseNativeTests/FilmMasterAcceptanceTests/testPictureSpanCacheReusesUntouchedAndMovedCuts",
    "AnimuseNativeTests/FilmSoundDeliveryAuditTests/testExportedThirtySecondStereoMixPassesTheDecodedAudit",
    "AnimuseNativeTests/PlaybackClockAcceptanceTests/testEmptyDocumentWaitsForContentAndTheClockFollowsIt",
    "AnimuseNativeTests/PlaybackClockAcceptanceTests/testPlaybackAnnouncesTheClockOncePerProjectFrame",
    "AnimuseNativeTests/MohoOverlayAcceptanceTests/testLayerRotationPatchesAnExistingNativeValueWithoutResampling",
    "AnimuseNativeTests/MohoOverlayAcceptanceTests/testLayerScalePatchesOnlyTheExistingNativeAxisValue",
    "AnimuseNativeTests/MohoOverlayAcceptanceTests/testSparseMirroredScaleKeepsNativeFlipAndAnimatedZ",
    "AnimuseNativeTests/MohoOverlayAcceptanceTests/testExistingOpacityAndCameraZoomKeysKeepTheirSourceClocks",
    "AnimuseNativeTests/MohoOverlayAcceptanceTests/testSparseCameraPanAndZoomPreserveAnimatedDepth",
    "AnimuseNativeTests/MohoOverlayAcceptanceTests/testSparseLayerTranslationPreservesAnimatedZAndSetup",
)
EXTRA = PRODUCTION + (
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testFaceVolumeFollowsKeyLightAndPreservesEyeAndJawRegistration",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testCloseupHighlightsKeepIrisIdentityAndMovingLockAddresses",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testLocalLightSurvivesReflectionCutsAndReopen",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testLayeredHairUsesOnlyTheExposedInsetAndKeepsMotionSlots",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testMotionShadeTracksSkirtCompressionWithoutTouchingUserPaint",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testSplitFoldCarriesOneTaperAcrossTheClosingCommand",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testBodyInkFollowsExposedEdgesAndLeavesContactArtUntouched",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testOriginalArmGapBetweenQuarterPointsFailsWithOrWithoutSleeve",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testFrontFaceBeatRequiresSameStationaryView",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testPairedEyesShareTravelAndBlinkWithDifferentApertures",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testSpeechPeakRejectsNoiseClosuresAndFlatDelivery",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testNeutralVoiceAccentsEyesAndEasesLipsAfterReopen",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testJawMeshFollowsNeutralSpeechAndPreservesHairKeys",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testFallingTearAndStrainStayOnTheAuthoredShot",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testEmotionalInkFollowsSpeechAndKeepsTheHeadRegistered",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testStrongExpressionsRespectExplicitDeliveryAndBlink",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testFaceAccentFollowsGazeAndProtectsDirectedEyes",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testCurvedLipCornersAndSpeechBoundariesSurviveReopen",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testFaceBeatFixationSurvivesMirrorsAndRetimedBlinks",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testSpeakingAndSilentFixationsSharePupilPositions",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testRefinedFaceBeatFollowsPictureClockAndPreservesVowelSwitch",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testRefinedOpenHandRejectsCrossingAndHollowFingerBodies",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testPortraitInkFollowsTheLidWithoutChangingGazeOrSourcePaths",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testDirectionalFinishKeepsTheDrawingAndDoesNotStackOnResume",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testPropValueContrastMustBelongToAdjoiningPlanesOnTheSubject",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testOriginalViewsKeepPaintedIdentityThroughNativeAngleSwitchAndReopen",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testRetakeProtectsPaintedEyeSpacingIrisSidesAndCostumeOrder",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testOriginalHingeSplitSurvivesSmallCorrectionsAndRejectsDrift",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testOriginalCrossViewRejectsCoveredEyesWrongActorAndHiddenPalette",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testOriginalCharacterPreservesRealEditablePartsAndRejectsFlatOrUnpaintedBind",
    "AnimuseNativeTests/OriginalArtAcceptanceTests/testOriginalSceneryInstallsMeasuredPlanesAndRejectsFlatOrOccludedDepth",
    "AnimuseNativeTests/EpisodeMovieLineageAcceptanceTests/testValidUnboundEpisodeMovieRequiresFrozenRenderEvenWithSameDecodedSound",
    "AnimuseNativeTests/EpisodePropContinuityTests/testColdSeriesPropReusesExactArtAndPreviousHolderWithoutPromotingDraft",
    "AnimuseNativeTests/EpisodePropContinuityTests/testNativeLinkedPropFollowsProvedTransferAndRejectsAnUnprovenOwner",
    "AnimuseNativeTests/DialogueHandoffSequenceTests/testTurnHandoffRetakeRejectsChangedLocalSleeveInkNotUnrelatedCamera",
    "AnimuseNativeTests/SideWalkPropContinuityAcceptanceTests/testRecipientCloseUpKeepsOffscreenGripAndRejectsFalseInFrameProofThroughRetake",
    "AnimuseNativeTests/HandoffGripPaintAcceptanceTests/testPosePaintDistinguishesRealContactFromSleeveCoverAndWindingHole",
    "AnimuseNativeTests/SideWalkPropContinuityAcceptanceTests/testReceivingActorWalksAwayWithSameEditablePropAndNativeFeet",
    "AnimuseNativeTests/SideWalkPropContinuityAcceptanceTests/testTwentyFourSecondSideWalkAndHandoffStayEditableThroughConversation",
    "AnimuseNativeTests/SideWalkPropContinuityAcceptanceTests/testWalkAndAcceptedPropCarryDetectSeparateCalibratedDefects",
    "AnimuseNativeTests/EpisodeSceneContinuityTests/testSeriesRevisitUsesAcceptedSetAndOnlyUnseenPlaceGetsNewArt",
    "AnimuseNativeTests/EpisodeSceneContinuityTests/testSeriesSetPredecessorFailsClosedOnMissingOrForeignArchive",
    "AnimuseNativeTests/EpisodePublicationRecoveryTests/testPublicationReopensBeforeAndAfterFirstDocumentWrite",
    "AnimuseNativeTests/EpisodePublicationRecoveryTests/testPublicationConflictPreservesEditedAndCorruptFiles",
    "AnimuseNativeTests/EpisodePublicationRecoveryTests/testSeriesManifestAdoptsTwoEpisodesWithoutRestagingOrLosingContinuity",
    "AnimuseNativeTests/EpisodePublicationRecoveryTests/testEpisodeCastPublicationOnlyRestoresExactAcceptedPredecessor",
    "AnimuseNativeTests/EpisodePublicationRecoveryTests/testEpisodeCastRefusesSwapsAndInvisibleFrontMouthsWithoutOverwriting",
    "AnimuseNativeTests/EpisodePublicationRecoveryTests/testExplicitWardrobeAcrossEpisodesPreservesRigArtAndAcceptedArchive",
    "AnimuseNativeTests/EpisodePublicationRecoveryTests/testWardrobeRejectsStaleSwatchAndNonGarmentWithoutChangingAcceptedArt",
    "AnimuseNativeTests/DialogueHandoffSequenceTests/testSequenceClockOwnershipAndUnsupportedSameShot",
    "AnimuseNativeTests/DialogueHandoffSequenceTests/testEditableSequenceKeepsGripAndSpeechAcrossIsolatedRetake",
    "AnimuseNativeTests/DialogueHandoffSequenceTests/testAuthoredTurnThenGiveRequiresSettledSilentFrontView",
    "AnimuseNativeTests/DialogueHandoffSequenceTests/testSameShotTurnThenGiveReopensWithOnePropAndVerifiedPalms",
    "AnimuseNativeTests/DialogueHandoffSequenceTests/testSettledRecipientVoicePreservesReopenedPropAndPalms",
    "AnimuseNativeTests/DialogueHandoffSequenceTests/testTimedGiverAndRecipientSpeakOnTheirOwnVisibleFaces",
    "AnimuseNativeTests/TurnHandoffVoiceFooterTests/testLockedExplicitReceiverFooterPreservesFrameAndNeverBecomesVisualText",
    "AnimuseNativeTests/ProductionAgentTests/testSettledReceiverVoiceRequiresExactTimedWindowAndOriginalRole",
    "AnimuseNativeTests/ProductionAgentTests/testTimedGiverAndReceiverUseDisjointSettledMouthWindowsAndOneVisualRequest",
    "AnimuseNativeTests/MohoOverlayAcceptanceTests/testReviewedOrderAndLongerTailMatchNativeFrames",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testExplicitOfflineConflictCannotSpendOrStripPrivacyOnRetry",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testTimedDialogueThroughSendChat",
    "AnimuseNativeTests/ProductionAgentTests/testTravelOnlyWalkDecodingClockAndReview",
    "AnimuseNativeTests/ProductionAgentTests/testAutomaticWalkHoldsBothFeetAndRecoversAuthoredHeadOnReopen",
    "AnimuseNativeTests/DirectorIdentityAnchorTests/testDrapeGuardsDiagonalAndConcavePaintIslandsButAllowsAuthoredOverlap",
    "AnimuseNativeTests/ProductionAgentTests/testSeriesEditablePackageBindingAndLegacyMigration",
    "AnimuseNativeTests/ProductionAgentTests/testVisualConsecutiveWindowsUseNativeTransitionAndStayInsideCut",
    "AnimuseNativeTests/ProductionAgentTests/testTurnBeforeGiveKeepsLateContactClockAndRejectsUnapprovedCombinations",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testRetakeRefusesLiveWardrobeLeakAfterAnOtherwiseExactCut",
    "AnimuseNativeTests/ProductionAgentTests/testReviewIsBoundToOneDeliveredMovieAndSurvivesRelaunch",
    "AnimuseNativeTests/DirectorIdentityAnchorTests/testDrapesFollowActorAcrossWalkButIgnoreCameraAndResetAtCuts",
    "AnimuseNativeTests/DirectorIdentityAnchorTests/testDrapeContactAndReflection",
    "AnimuseNativeTests/DirectorIdentityAnchorTests/testClothEdgesCannotCrossEachOtherOrTunnelThroughWrist",
    "AnimuseNativeTests/DirectorIdentityAnchorTests/testLiveDrapeIsSeekableAndUsesEditedMotionWithoutRebaking",
    "AnimuseNativeTests/DirectorIdentityAnchorTests/testOcclusionCompletesOnlyAnOpaqueSameColourGapAndChangesRank",
    "AnimuseNativeTests/DirectorIdentityAnchorTests/testViewRegistrationRejectsBeltMovedToCollar",
    "AnimuseNativeTests/ProductionAgentTests/testMusicCueFollowsFinalDialogueClock",
    "AnimuseNativeTests/ProductionAgentTests/testTimedLensUsesExposureEndpointsWithoutRetimingActors",
    "AnimuseNativeTests/ProductionAgentTests/testStationaryGestureTimingKeepsShotCameraAndPartnerClock",
    "AnimuseNativeTests/ProductionAgentTests/testColourRelayIsOptInAndSharesTheLockedShotClock",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testExpressiveParagraphThroughSendChat",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testDrawnDialogueRestoresInkAndExpressiveCels",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testShotReverseShotUsesNamedSpeakerAndEstablishesAxis",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testCinematicHarborReturnsToTheSameEditableSet",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testSceneRecallMatchesPreviousVisitThroughSendChat",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testActionMatchKeepsOneGestureAcrossACutThroughSendChat",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testOfflinePropSideWalkKeepsOriginalThroughSendChat",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testOfflineDuetSideWalkDoesNotGenerateStockFilmThroughSendChat",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testDialogueLeadKeepsEditableStemsAndReactionThroughSendChat",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testDialogueFirstKeepsEditableMixBusesThroughSendChat",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testDialogueTailKeepsEditableStemsAndReactionThroughSendChat",
    "AnimuseNativeTests/AutoRig28AcceptanceTests/testChatCanSplitTwoActorsBeforeAnyInspectorAction",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testPreviewContinuesWithTheSameReviewedBoardAndAssets",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testNovelAdaptationRetainsWordsAndReportsOriginalRanges",
    "AnimuseNativeTests/DrawnVoiceStoryReviewTests/testLongNovelKeepsChapterOrderAndCompleteDialogue",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testCancelAtFirstRealPreviewPreservesOriginal",
    "AnimuseNativeTests/FilmAgentAcceptanceTests/testArtworkTimeoutCanExplicitlyContinueInSameWindowOnly",
    "AnimuseNativeTests/ChatAttachmentAcceptanceTests/testDraftOwnsPickedMediaBeforeRemovalAndUndo",
    "AnimuseNativeTests/ChatAttachmentAcceptanceTests/testStagedAudioFailureAndCancellationNeverTouchOriginal",
    "AnimuseNativeTests/ChatAttachmentAcceptanceTests/testDryVoiceSwitchTableFromComposer",
    "AnimuseNativeTests/ChatAttachmentAcceptanceTests/testReferenceFromComposerSurvivesInEditableFilmAndDecodedShots",
    "AnimuseNativeTests/VideoFaceAcceptanceTests/testVisionRefusesFeaturelessSource",
    "AnimuseUITests/ConversationFilmUITests/testOneSentenceProducesPlayableMP4WithoutLeavingChat",
    "AnimuseUITests/ConversationFilmUITests/testManualToolCanOpenWithoutChangingMode",
    "AnimuseUITests/ConversationFilmUITests/testTaskSwitchKeepsDraftAndHistory",
    "AnimuseNativeTests/PortableActionAcceptanceTests/testMappedSwitchRetargetCopyAndSourceEditMetal",
    "AnimuseNativeTests/ClothStageAcceptanceTests/testClothPromptPackAndMetal",
    "AnimuseNativeTests/MohoOverlayAcceptanceTests/testReviewedPointBindingPreservesOriginalAndMetalPixels",
    "AnimuseNativeTests/PhysicsBakeAcceptanceTests/testCollisionPromptPackAndMetal",
    "AnimuseNativeTests/PhysicsBakeAcceptanceTests/testDelayedSpringPromptPackAndMetal",
    "AnimuseNativeTests/PhysicsBakeAcceptanceTests/testKeyedObstacleUsesIncomingVelocityAndPreservesOriginalTrack",
    "AnimuseNativeTests/NestedReferencesAcceptanceTests/testPrivatePointKeysReadBackFromMetal",
    "AnimuseNativeTests/NestedReferencesAcceptanceTests/testPrivateBezierHandlesStayOnTheirSideInMetal",
    "AnimuseNativeTests/NestedReferencesAcceptanceTests/testInteriorPointColoursFollowAnimatedVertexInMetal",
    "AnimuseNativeTests/NestedReferencesAcceptanceTests/testC09PlateRefreshAndKeyedLightMetal",
    "AnimuseUITests/FileDeskUITests/testPackReviewCancelThenGenerateLocalCopy",
    "AnimuseNativeTests/TimelineRangeAcceptanceTests/testFractionalPreviewRangeSurvivesSaveUndoAndReopen",
    "AnimuseNativeTests/TimelineRangeAcceptanceTests/testReviewedColumnMoveChangesPoseAndRejectsStaleCommit",
    "AnimuseNativeTests/MixedDeliveryAcceptanceTests/testApprovedBatchRangeAndPortablePackage",
    "AnimuseNativeTests/MixedDeliveryAcceptanceTests/testLocalChatBatchConsentNativeReelAndRetry",
    "AnimuseNativeTests/MixedDeliveryAcceptanceTests/testPortraitSwitchMetalResidency",
    "AnimuseUITests/MouthCorrectionUITests/testMouthSheetReachableFromAdvancedExport",
    "AnimuseNativeTests/MouthCorrectionAcceptanceTests/testStereoGateRetakeUndoAndMetal",
    "AnimuseNativeTests/VectorAuthoringAcceptanceTests/testMagnetDrivesReopenedMetalPixels",
    "AnimuseNativeTests/GroundedGaitAcceptanceTests/testWorldSpaceFootfallsSurviveRoundTripAndMetal",
    "AnimuseNativeTests/FrameClockAcceptanceTests/testFractionalClockUndoReopenAndAudioMovie",
    "AnimuseNativeTests/ProResAudioAcceptanceTests/testChatConfirmationAndStaleMasterDoNotExport",
    "AnimuseNativeTests/ProResAudioAcceptanceTests/testVoicedMovieRetainsEncodedAlphaAndExactPCM",
    "AnimuseNativeTests/MohoOverlayAcceptanceTests/testSourceOutlinePreservesControlPointsAndNativePixels",
    "AnimuseNativeTests/GeometryPresetAcceptanceTests/testReopensEditableGeometryAndReadsMetalPixels",
    "AnimuseNativeTests/FilmMasterAcceptanceTests/testMasterEditUndoReopenAndRender",
    "AnimuseNativeTests/FilmMasterAcceptanceTests/testSoundOnlyRetakeReviewAuditionAndUndo",
    "AnimuseNativeTests/FilmMasterAcceptanceTests/testMasterRollMovesSharedCutAndPreservesBothTakes",
    "AnimuseNativeTests/FilmMasterAcceptanceTests/testMasterLiftLeavesBlackSilentGapWithoutRipple",
    "AnimuseNativeTests/FilmMasterAcceptanceTests/testMasterInsertSpanPreservesEveryOriginalFrameAndUsesDecodedSourcePCM",
    "AnimuseNativeTests/FilmMasterAcceptanceTests/testMasterRelocatePermutesEditablePictureAndStereoPCM",
    "AnimuseNativeTests/FilmMasterAcceptanceTests/testMasterOverwriteKeepsDurationAndUnselectedPCM",
    "AnimuseNativeTests/FilmMasterAcceptanceTests/testMasterExtractReviewsBothRetainedEdgesAndPreservesPCM",
    "AnimuseNativeTests/FilmMasterAcceptanceTests/testMasterSlipAdvancesSourceOnlyAndAuditionsBothHandles",
    "AnimuseNativeTests/FilmMasterAcceptanceTests/testMasterSlideMovesWholeCenterAndReviewsBothEdges",
    "AnimuseUITests/FilmMasterUITests/testAppendSplitApplyAndUndoMaster",
    "AnimuseNativeTests/NestedRigAcceptanceTests/testLinkedAnglesFollowActualMotionAndMuteSleepingExpressions",
    "AnimuseNativeTests/MohoOverlayAcceptanceTests/testSourceReopenPatchAndNativePixels",
    "AnimuseNativeTests/MohoOverlayAcceptanceTests/testChatAttachmentFrameHandleMainlineMatchesMetalReadback",
    "AnimuseUITests/GeometryPresetUITests/testCancelAndInsertEditableVector",
    "AnimuseUITests/EditorDeskUITests/testWorkspacePreviewCancelAndRecall",
    "AnimuseNativeTests/EditorDeskAcceptanceTests/testCustomBindingDrivesPlayheadAndLayout",
    "AnimuseNativeTests/MaskStackAcceptanceTests/testMixedMatteAnimationAndBlendModes",
    "AnimuseNativeTests/CineIrisAcceptanceTests/testShapedIrisDecodesAndRacksThroughMetal",
    "AnimuseNativeTests/GroupCompositeAcceptanceTests/testNestedGroupsMaskAndOpacityInMetal",
    "AnimuseNativeTests/CompositedMatteAcceptanceTests/testHiddenNestedMatteUsesChildEffectsAndIndependentAlpha",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testSharpNestedProjectedAlphaInMetalAndReview",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testSharpMatteOverscanAffectsReceiverGaussianOnly",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testPerEyeGaussianMatteRetainsExteriorAndFocusInMetal",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testSmartBlurMatteReallocatesOnZeroCrossingInMetal",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testFinitePupilReprojectsEachDeepMatteInMetal",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testStereoPupilShutterPreservesEyeCutAndEditedLocalClockInMetal",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testPupilDistanceOrderRecomputesForEveryEyeInMetal",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testPupilMaskExpansionSamplesOutsideCanvasInMetal",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testPupilMixedInkStackPreservesEyeAndBothPagesInMetal",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testPupilGroupInkSubtractsBeforeOuterExpansionInMetal",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testPupilPNGUsesDecodedAlphaNotPigmentInMetal",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testFixedPlateTurnPreservesPupilPNGAlphaInMetal",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testObliquePlateUsesSignedLocalAxesInMetal",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testMonoGaussianShutterRebuildsMatteAtEachRay",
    "AnimuseNativeTests/ProjectedMatteAcceptanceTests/testStereoGaussianMatteShutterKeepsIndependentEyeAndTime",
    "AnimuseNativeTests/ParticleMatteAcceptanceTests/testParticleSourcesAndReceiversCompositeOnceInMetal",
    "AnimuseNativeTests/GroupCompositeAcceptanceTests/testCrossPlaneIsolationOcclusionAndRackInMetal",
    "AnimuseNativeTests/NestedReferencesAcceptanceTests/testNestedRefreshRoundTripAndPixels",
    "AnimuseNativeTests/NestedReferencesAcceptanceTests/testSavedRigPerformanceReopensWithoutShelfInMetal",
    "AnimuseNativeTests/NestedReferencesAcceptanceTests/testWholeRigMatteTracksSourceAndFreezesOnDetachInMetal",
    "AnimuseNativeTests/NativeAcceptanceTests/testSegmentRecoveryReassemblesGlobalFramesAndAudio",
    "AnimuseNativeTests/CanvasSnapAcceptanceTests/testGridAlignmentReopensAndMovesNativePixels",
    "AnimuseNativeTests/CanvasSnapAcceptanceTests/testProjectedKnotGestureIsOneUndoAndSurvivesMetalReadback",
    "AnimuseNativeTests/LayerProductionAcceptanceTests/testMetadataSearchOneUndoAndNeverEntersPicture",
    "AnimuseUITests/LayerProductionUITests/testFinderRejectsNoMatchAndShowsExistingLayers",
    "AnimuseNativeTests/LayerBatchAcceptanceTests/testBucketCompositedFrameAndEditableTrace",
    "AnimuseNativeTests/CurveStudioAcceptanceTests/testSavedGroupCurveUndoRedo",
    "AnimuseNativeTests/CurveStudioAcceptanceTests/testOutgoingOscillationKeepsNeighboringSegmentInMetal",
    "AnimuseNativeTests/CurveStudioAcceptanceTests/testFractionalFrameSteppingHoldsAtNativeRender",
    "AnimuseUITests/CurveStudioUITests/testOpenMultiCurveEditor",
    "AnimuseUITests/TimelineFinderUITests/testFindZoomTrackAndReturnWithNoHiddenSelection",
    "AnimuseNativeTests/PathFollowAcceptanceTests/testAnimatedHiddenRailChangesRealMetalPixelsAndSurvivesSeeking",
    "AnimuseNativeTests/PathFollowAcceptanceTests/testBentLongEdgeDoesNotStayStraightOnMetal",
    "AnimuseNativeTests/WarpCageAcceptanceTests/testVectorAndImageWarpAfterReopen",
    "AnimuseNativeTests/PlaybackAppearanceAcceptanceTests/testActionCycleAndGuideDoesNotLeakIntoMetalFrames",
    "AnimuseNativeTests/PlaybackAppearanceAcceptanceTests/testSingleFrameMirrorReviewReopenAndMetal",
    "AnimuseUITests/TimelineRippleUITests/testPreviewCommitUndo",
    "AnimuseNativeTests/TimelineRippleAcceptanceTests/testFrameAndSampleBoundaries",
    "AnimuseNativeTests/SmartShapeAcceptanceTests/testSignedCorrectivesInMetal",
    "AnimuseNativeTests/MeshSceneAcceptanceTests/testSharedDepthAndProjectiveImageReachMetal",
    "AnimuseNativeTests/MeshSceneAcceptanceTests/testOBJSeamedUVOpacityReopensInMetal",
    "AnimuseNativeTests/PaintStyleAcceptanceTests/testLinkedPaintPlaybackMetal",
    "AnimuseNativeTests/MeshDepth20AcceptanceTests/testMeshFocusMovesOnlyOneEdgeAtATimeInMetal",
    "AnimuseNativeTests/OrderedToolsAcceptanceTests/testOrderedPlanningRequiresReviewAndPaintsReopenedProject",
    "AnimuseNativeTests/OrderedToolsAcceptanceTests/testToolFinderSearchIsLocalAndResolvesChineseLabel",
    "AnimuseNativeTests/InkFlow21AcceptanceTests/testAlternatingRevealAndMotionBoilReachMetal",
    "AnimuseNativeTests/CameraSubjectAcceptanceTests/testPhotographicDefocusChangesActualBackgroundContrast",
    "AnimuseNativeTests/CameraSubjectAcceptanceTests/testFollowKeepsMovingLayerCenteredAndRespectsOutsideCue",
    "AnimuseNativeTests/CameraSubjectAcceptanceTests/testFollowRigidImageMatchesEvaluatedBindingOffset",
    "AnimuseNativeTests/PlaneTravelAcceptanceTests/testTravelAgentRequiresExactAddressAndBothStops",
    "AnimuseNativeTests/PlaneTravelAcceptanceTests/testTravellingSheetOcclusionOnMetal",
    "AnimuseNativeTests/PerspectiveTurnAcceptanceTests/testTurnRendersBothSidesAndIntermediateOcclusion",
    "AnimuseNativeTests/ReviewDeskAcceptanceTests/testVerifiedReceiptUndoAndReopen",
    "AnimuseNativeTests/StageLaneAcceptanceTests/testNativeRigGateEditorialNotesAndMixer",
    "AnimuseNativeTests/TimelineRangeAcceptanceTests/testAutoFreezePoseKeysHoldAndMetalAfterReopen",
    "AnimuseNativeTests/PictureQCAcceptanceTests/testChatGateRenderSeekAndInvalidate",
    "AnimuseNativeTests/GroupCompositeAcceptanceTests/testLiveGroupMaskFutureReceiverInMetal",
    "AnimuseNativeTests/GroupCompositeAcceptanceTests/testFillOnlyAndExpressionProductInMetal",
    "AnimuseNativeTests/MixAutomationAcceptanceTests/testAutomationPansAtExactSampleAndPreviewDoesNotPublish",
    "AnimuseNativeTests/MixAutomationAcceptanceTests/testBusFirstThenImportAndPreview",
    "AnimuseNativeTests/MixAutomationAcceptanceTests/testStretchStereoFractionalClockAndReset",
    "AnimuseNativeTests/ExactWebAcceptanceTests/testReviewedExactWebWritesOneFileAtSourceClock",
    "AnimuseNativeTests/PSDSequenceAcceptanceTests/testReviewedNativeLayeredFrameRange",
    "AnimuseNativeTests/MovieClipAcceptanceTests/testReviewedMovieReverseReopenAudioAndMetal",
    "AnimuseNativeTests/AdvancedRigAcceptanceTests/testRealtimeFKUpdatesNativePixelsWithoutBaking",
    "AnimuseNativeTests/AdvancedRigAcceptanceTests/testOffsetCaptureAndHiddenControlsPreserveMetalPixels",
    "AnimuseUITests/FilmExposureUITests/testShutterPreviewAndCommitFromProperties",
    "AnimuseNativeTests/CurverAcceptanceTests/testCurveAndImageEndpointsInMetal",
    "AnimuseNativeTests/CurverAcceptanceTests/testSharedCurverEditAndDetachInMetal",
    "AnimuseNativeTests/PortableMediaAcceptanceTests/testRenamedOriginalsReachMetalAndAudio",
    "AnimuseUITests/StudioSuiteUITests/testShutterStereoReceiptRequiresCommit",
    "AnimuseNativeTests/StereoDeliveryAcceptanceTests/testStereoEyesAndMovie",
    "AnimuseNativeTests/StereoDeliveryAcceptanceTests/testProjectLinkedMeshReprojectsRealDepthForEachEye",
    "AnimuseUITests/BrushShelfUITests/testShelfChangesTipAndReturnsToDrawing",
    "AnimuseNativeTests/VectorBrushAcceptanceTests/testEditablePressureAndErasureMetal",
    "AnimuseNativeTests/VectorBrushAcceptanceTests/testOrdinaryFreehandPressureReopensAndRendersMetal",
    "AnimuseNativeTests/VectorBrushAcceptanceTests/testPressureOpacityChatPreviewRetuneAndMetal",
    "AnimuseNativeTests/LiquidClipInkAcceptanceTests/testNativeClipInkReopensAndRendersMetal",
    "AnimuseNativeTests/LocalRigAcceptanceTests/testPinMovesNearArtworkAndLeavesFarArtworkExact",
    "AnimuseNativeTests/FilmExposureAcceptanceTests/testMetalShutterGrainAndAlpha",
    "AnimuseNativeTests/JointPatchAcceptanceTests/testMovingSeamRetainsClippedNativePixels",
    "AnimuseUITests/StudioSuiteUITests/testGuideWithPressureKeyIsAReviewedUndoableEdit",
    "AnimuseUITests/StudioSuiteUITests/testRangeThenSettingsDoesNotRenderOrShare",
    "AnimuseUITests/StudioSuiteUITests/testNoDeviceAccessOrFileChooserOnOpen",
    "AnimuseNativeTests/MeshStageAcceptanceTests/testOBJDepthAndSwitchFramesReachMetal",
    "AnimuseNativeTests/FrameDeliveryAcceptanceTests/testNativeFrameRangeAndBitmaps",
    "AnimuseUITests/LiveCastUITests/testReviewedCastHandoffAndIndependentRehearsal",
    "AnimuseNativeTests/RigGraphAcceptanceTests/testReviewedParentSwitchAndJointLockInMetal",
    "AnimuseUITests/RigGraphUITests/testSwitchReleaseAndJointLock",
    "AnimuseNativeTests/LayerBatchAcceptanceTests/testGroupedMotionAndGapFillPreserveNativePixels",
    "AnimuseNativeTests/ChainIKAcceptanceTests/testReviewedChainCutAndBakedFKRenderInMetal",
    "AnimuseNativeTests/ChainIKAcceptanceTests/testReviewedLiveWeightedTargetsRenderInMetal",
    "AnimuseNativeTests/LuaAcceptanceTests/testLuaReviewPersistenceAndMetal",
    "AnimuseUITests/LuaWorkbenchUITests/testLuaHandoffCannotAutoRun",
    "AnimuseUITests/MotionTrackingUITests/testTrackingIsReachableAndDismisses",
    "AnimuseUITests/TimelineStudioUITests/testCameraKeyAndNumericInspector",
    "AnimuseUITests/MultiplaneUITests/testEnableAndKeyFocus",
    "AnimuseUITests/LayerCompUITests/testCaptureApplyAndRestore",
    "AnimuseUITests/BatchRenderUITests/testSavedProjectQueueSurvivesReopeningAndUnlocksOnReelRemoval",
    "AnimuseUITests/AudioMixerUITests/testMixerOpensFromAdvancedExport",
    "AnimuseUITests/AudioMixerUITests/testSoloBusReopensAsDraft",
    "AnimuseUITests/AudioMixerUITests/testResetTimeScaleKeepsOriginalMasterPending",
    "AnimuseUITests/CelExposureUITests/testPortableShelfStartsWithNoConsent",
)
EXCLUDE = {".DS_Store", "xcuserdata", "build", "__pycache__"}
OLD_ID = "com.minis.animuse"


class Blocked(Exception):
    pass


def run(*args, cwd=None, timeout=90):
    try:
        return subprocess.check_output(args, cwd=cwd, text=True, timeout=timeout).strip()
    except (OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as exc:
        raise Blocked(f"{args[0]} command failed: {exc}") from exc


def provenance(root=ROOT, project_spec=None):
    """Hash only the app, both test suites and generation spec—not local app data."""
    digest = hashlib.sha256()
    files = [root / "project.yml"]
    for folder in ("Animuse", "UITests", "NativeTests"):
        if (root / folder).is_symlink():
            raise Blocked("Refusing to copy a linked source directory")
        for p in (root / folder).rglob("*"):
            if EXCLUDE.intersection(p.relative_to(root).parts):
                continue
            if p.is_symlink():
                raise Blocked("Refusing to copy linked inputs into the acceptance build")
            if p.is_file():
                files.append(p)
    for p in sorted(files):
        if p.is_symlink() or root.resolve() not in p.resolve().parents:
            raise Blocked("A test source is a symbolic link outside the accepted snapshot")
        path = p.relative_to(root).as_posix()
        data = project_spec if path == "project.yml" and project_spec is not None else p.read_bytes()
        digest.update(path.encode() + b"\0" + hashlib.sha256(data).digest())
    return digest.hexdigest()


def check_manifest(tests, root=ROOT):
    spec = (root / "project.yml").read_text()
    if f"  {SCHEME}:" not in spec:
        raise Blocked("Acceptance scheme is absent")
    if len(tests) != len(set(tests)):
        raise Blocked("Duplicate test identifier in manifest")
    folders = {"AnimuseUITests": "UITests", "AnimuseNativeTests": "NativeTests"}
    # XCTest discovers methods on the case, including extensions in other
    # files. The filename is not evidence that a method belongs to a case.
    types = re.compile(r"^(?:(?:@\w+|final|public|private|open|internal|fileprivate|nonisolated)\s+)*"
                       r"(?:class|extension|struct|enum|actor|protocol)\s+(\w+)\b", re.M)
    methods = re.compile(r"^[ \t]+(?:(?:@\w+|public|private|internal|final|nonisolated|override)[ \t]+)*"
                         r"func[ \t]+(test\w+)[ \t]*\(", re.M)
    indexed = {}
    for path in tests:
        target, cls, name = path.split("/")
        if f"- {target}" not in spec or target not in folders:
            raise Blocked("Missing test target: " + path)
        if target not in indexed:
            counts = {}
            for file in (root / folders[target]).rglob("*.swift"):
                source = file.read_text()
                declarations = list(types.finditer(source))
                for i, decl in enumerate(declarations):
                    tail = declarations[i+1].start() if i+1 < len(declarations) else len(source)
                    end_of_type = re.search(r"^}", source[decl.end():tail], re.M)
                    if end_of_type:
                        tail = decl.end() + end_of_type.start()
                    for method in methods.finditer(source, decl.end(), tail):
                        key = (decl[1],method[1])
                        counts[key] = counts.get(key,0) + 1
            indexed[target] = counts
        if indexed[target].get((cls,name)) != 1:
            raise Blocked("Missing or ambiguous test: " + path)


def make_snapshot(folder, bundle, root=ROOT, expected=None):
    """Build a disposable copy so XcodeGen never touches an existing project."""
    baseline = expected if expected is not None else provenance(root)
    original_spec = (root / "project.yml").read_bytes()
    folder.mkdir()
    for name in ("Animuse", "UITests", "NativeTests"):
        shutil.copytree(root / name, folder / name, ignore=shutil.ignore_patterns(*EXCLUDE))
    # Check what Xcode will actually receive before any isolation rewrites.
    if provenance(folder, project_spec=original_spec) != baseline:
        raise Blocked("Source snapshot differs from the recorded source hash")
    spec = original_spec.decode("utf-8")
    for suffix in ("", ".uitests", ".nativetests"):
        key = "PRODUCT_BUNDLE_IDENTIFIER: "
        original = key + OLD_ID + suffix + "\n"
        if spec.count(original) != 1:
            raise Blocked("Recheck bundle ID isolation after changing project.yml")
        spec = spec.replace(original, key + bundle + suffix + "\n")
    entitlement = "CODE_SIGN_ENTITLEMENTS: Animuse/Animuse.entitlements"
    if spec.count(entitlement) != 1:
        raise Blocked("Recheck iCloud isolation after changing project.yml")
    spec = spec.replace(entitlement, 'CODE_SIGN_ENTITLEMENTS: ""')
    (folder / "project.yml").write_text(spec)


def simulator(data, family, major=None):
    """Select an installed runtime and a compatible contemporary phone/tablet."""
    eligible = []
    for r in data.get("runtimes", []):
        if not r.get("isAvailable") or ".SimRuntime.iOS-" not in r.get("identifier", ""):
            continue
        version = tuple(map(int, re.findall(r"\d+", r.get("version", ""))))
        if not version or version[0] < 17:
            continue
        if major is not None and version[0] != major:
            continue
        supported = r.get("supportedDeviceTypes") or data.get("devicetypes", [])
        for d in supported:
            if not d.get("name", "").startswith(family + " ") or not d.get("identifier"):
                continue
            if not r.get("supportedDeviceTypes"):
                versions = tuple((list(version) + [0, 0])[:3])
                encoded = (versions[0] << 16) + (versions[1] << 8) + versions[2]
                if not d.get("minRuntimeVersion", 0) <= encoded <= d.get("maxRuntimeVersion", 0xffffffff):
                    continue
            name = d["name"]
            nums = re.findall(r"\d+", name)
            generation = int(nums[0]) if nums else 0
            if family == "iPhone":
                rank = (generation, "Pro" in name, "Max" in name)
            else:
                rank = ("Pro" in name, generation, name)
            eligible.append((version, rank, d["identifier"], r["identifier"], name))
    if not eligible:
        requirement = f"iOS {major}.x" if major is not None else "iOS 17+"
        raise Blocked(f"No compatible {family} device type for an installed {requirement} simulator")
    _, _, device_type, runtime, label = max(eligible)
    return device_type, runtime, label


def validate_results(summary, results, expected, device_id, physical):
    """A green xcodebuild, empty bundle or XCTSkip must not produce a green receipt."""
    if summary.get("result") != "Passed":
        raise Blocked("Test run did not pass")
    for key in ("failedTests", "skippedTests", "expectedFailures"):
        if summary.get(key, 0) != 0:
            raise Blocked("Nonzero failures/skips: " + key)
    if summary.get("totalTestCount") != len(expected) or summary.get("passedTests") != len(expected):
        raise Blocked("The exact number of mandatory cases did not pass")
    devices = results.get("devices") or [item.get("device", {}) for item in summary.get("devicesAndConfigurations", [])]
    if not devices:
        raise Blocked("No execution destination in result bundle")
    for device in devices:
        kind = str(device.get("platform", "")).lower()
        if not kind.startswith("ios") or ("simulator" in kind) == physical:
            raise Blocked("Apple execution platform mismatch")
        if str(device.get("deviceId", "")).lower() != device_id.lower():
            raise Blocked("Apple execution device does not match the requested destination")

    found = []
    def visit(node, parents):
        names = parents + [str(node.get("name", "")), str(node.get("nodeIdentifier", ""))]
        if node.get("nodeType") == "Test Case":
            if node.get("result") != "Passed":
                raise Blocked("A test did not pass: " + str(node.get("name")))
            trail = "/".join(names)
            matches = []
            for path in expected:
                _, cls, method = path.split("/")
                if (re.search(r"(?<!\w)" + re.escape(cls) + r"(?!\w)", trail) and
                    re.search(r"(?<!\w)" + re.escape(method) + r"(?!\w)", trail)):
                    matches.append(path)
            if len(matches) != 1:
                raise Blocked("Unknown or ambiguous test in xcresult: " + str(node.get("name")))
            found.append(matches[0])
        for sub in node.get("children", []):
            visit(sub, names)
    for node in results.get("testNodes", []):
        visit(node, [])
    if sorted(found) != sorted(expected):
        raise Blocked("Missing or repeated mandatory case")
    return sorted(found)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--list", action="store_true", help="only validate the test manifest, without an Apple run")
    selection = parser.add_mutually_exclusive_group()
    selection.add_argument("--extended", action="store_true", help="also run existing editor and film UI tests")
    selection.add_argument("--production", action="store_true", help="run the targeted novel-to-film cases")
    selection.add_argument("--case", metavar="TARGET/CLASS/METHOD", action="append",
                           help="run only this manifest test; repeat for several")
    parser.add_argument("--ios-major", metavar="N", type=int,
                        help="require this installed Simulator major instead of using the newest")
    destination = parser.add_mutually_exclusive_group()
    destination.add_argument("--ipad", action="store_true", help="use a fresh iPad simulator")
    destination.add_argument("--device", metavar="UDID", help="use this specific unlocked physical iOS device")
    parser.add_argument("--team", metavar="TEAMID", help="existing Apple development team, required for --device")
    parser.add_argument("--bundle", metavar="BUNDLE_ID", help="dedicated test-only app identifier, must end in .acceptance")
    args = parser.parse_args()
    if args.ios_major is not None and (args.device or args.ios_major < 17):
        parser.error("--ios-major is for Simulator only and must be 17 or newer")
    if args.case:
        catalog = TESTS + EXTRA
        if len(set(args.case)) != len(args.case):
            parser.error("each --case must be unique")
        if any(case not in catalog for case in args.case):
            parser.error("--case must exactly match a test from --extended --list")
        tests, label = tuple(args.case), "focused"
    elif args.production:
        tests, label = PRODUCTION, "production"
    elif args.extended:
        tests, label = TESTS + EXTRA, "extended"
    else:
        tests, label = TESTS, "smoke"
    check_manifest(tests)
    if args.list:
        print("Manifest validation only (no Apple execution):")
        print(*tests, sep="\n")
        return
    if args.device:
        if not re.fullmatch(r"(?:[0-9a-fA-F]{8}-[0-9a-fA-F]{16}|[0-9a-fA-F]{40})", args.device):
            parser.error("--device must be a physical iOS UDID")
        if not re.fullmatch("[A-Z0-9]{10}", args.team or ""):
            parser.error("physical testing requires an existing 10-character --team")
        if not re.fullmatch(r"(?:[A-Za-z][A-Za-z0-9-]*\.){2,}acceptance", args.bundle or ""):
            parser.error("use a separate pre-provisioned test app --bundle ending in .acceptance")
    elif args.team or args.bundle:
        parser.error("the simulator does not take signing or bundle arguments")
    if platform.system() != "Darwin":
        raise Blocked("macOS with Xcode 26+, iOS SDK and XcodeGen required. No Apple tests ran.")
    for name in ("xcodebuild", "xcrun", "xcodegen"):
        if not shutil.which(name):
            raise Blocked("Missing tool: " + name)
    xcode = run("xcodebuild", "-version")
    match = re.search(r"Xcode (\d+)", xcode)
    if not match or int(match[1]) < 26:
        raise Blocked("Select Xcode 26 or newer")
    out_parent = ROOT / "build" / "apple-acceptance"
    out_parent.mkdir(parents=True, exist_ok=True)
    key = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ") + "-" + uuid4().hex[:8]
    out = out_parent / key
    out.mkdir()
    print("Evidence:", out, flush=True)
    receipt = {"outcome": "NOT RUN", "source_sha256": provenance(), "expected": list(tests),
               "selection": label,
               "platform": "physical iOS" if args.device else "iOS Simulator",
               "Xcode": xcode, "XcodeGen": run("xcodegen", "--version"),
               "online_model": "not tested", "iCloud": "not tested", "production_signing": "not tested"}
    def save():
        (out / "receipt.json").write_text(json.dumps(receipt, indent=2, ensure_ascii=False) + "\n")
    save()
    new_sim = None
    try:
        with tempfile.TemporaryDirectory(prefix="AnimuseAccept-") as temp:
            src = Path(temp) / "input"
            make_snapshot(src, args.bundle or OLD_ID + ".acceptance", expected=receipt["source_sha256"])
            receipt["isolated_snapshot_sha256"] = provenance(src)
            save()
            run("xcodegen", "generate", cwd=src)
            signing = []
            if args.device:
                uid = args.device
                dest = f"platform=iOS,id={uid}"
                signing = ["DEVELOPMENT_TEAM=" + args.team]
            else:
                family = "iPad" if args.ipad else "iPhone"
                dtype, runtime, label = simulator(json.loads(run("xcrun", "simctl", "list", "-j")), family, args.ios_major)
                receipt.update({"simulator": label, "runtime": runtime})
                uid = run("xcrun", "simctl", "create", "Animuse-Acceptance-" + key, dtype, runtime)
                if not re.fullmatch(r"[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}", uid):
                    raise Blocked("Unexpected simulator identifier; refusing to alter any other simulator")
                new_sim = uid
                run("xcrun", "simctl", "bootstatus", uid, "-b", timeout=300)
                dest = f"platform=iOS Simulator,id={uid}"
            result = out / "tests.xcresult"
            cmd = ["xcodebuild", "test", "-project", "Animuse.xcodeproj", "-scheme", SCHEME,
                   "-configuration", "Debug", "-destination", dest, "-destination-timeout", "90",
                   "-parallel-testing-enabled", "NO", "-maximum-concurrent-test-simulator-destinations", "1",
                   "-derivedDataPath", str(Path(temp) / "DerivedData"), "-resultBundlePath", str(result)]
            cmd += ["-only-testing:" + s for s in tests] + signing
            receipt["outcome"] = "RUNNING"
            save()
            with (out / "xcodebuild.log").open("w") as log:
                status = subprocess.run(cmd, cwd=src, stdout=log, stderr=subprocess.STDOUT, timeout=2700)
            if not result.is_dir():
                raise Blocked("No xcresult; check xcodebuild.log")
            data = {}
            for kind in ("summary", "tests"):
                value = run("xcrun", "xcresulttool", "get", "test-results", kind, "--path", str(result))
                (out / (kind + ".json")).write_text(value + "\n")
                data[kind] = json.loads(value)
            if status.returncode:
                raise Blocked("xcodebuild failed; see the local log and xcresult")
            passed = validate_results(data["summary"], data["tests"], tests, uid, bool(args.device))
            if (provenance() != receipt["source_sha256"]
                    or provenance(src) != receipt["isolated_snapshot_sha256"]):
                raise Blocked("Sources or isolated build inputs changed during testing; rerun for a matching receipt")
            receipt["passed"] = passed
            receipt["outcome"] = "PASS (selected Apple cases only)"
            save()
            print(receipt["outcome"], receipt["platform"], len(passed))
    except BaseException as exc:
        receipt.update(outcome="INCOMPLETE OR FAILED", reason=str(exc))
        save()
        raise
    finally:
        if new_sim:
            for operation in ("shutdown", "delete"):
                try:
                    run("xcrun", "simctl", operation, new_sim, timeout=120)
                except Blocked:
                    print("Check disposable simulator cleanup in Xcode:", operation, new_sim, file=sys.stderr)


if __name__ == "__main__":
    try:
        main()
    except (Blocked, OSError, ValueError, subprocess.TimeoutExpired) as error:
        print("BLOCKED:", error, file=sys.stderr)
        sys.exit(2)
