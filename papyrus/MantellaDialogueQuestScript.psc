ScriptName User:MantellaDialogueQuestScript Extends Quest

Scene Property MantellaScene Auto
ReferenceAlias Property MantellaSpeakerAlias Auto
ReferenceAlias Property MantellaSpeakerAlias2 Auto ; belongs to MantellaScene2 (its own Primary Actor Alias), NOT a second alias on the original scene - see MantellaScene2's comment below for why this changed.
Scene Property MantellaScene2 Auto ; second, fully separate Scene object - CK-side duplicate of MantellaScene needed before this does anything. Superseded a same-scene two-alias approach (MantellaSpeakerAlias2 used to live ON MantellaScene) after real in-game evidence disproved it: Path hook logs showed the engine's own voice-type/FaceFX query (visible BEFORE any of our code's redirect logic runs) never moves off whoever spoke first in a scene session, regardless of how many times ForceRefTo/ForceStart were called with a correctly-resolved different actor. That points at something cached on the Scene INSTANCE itself, set once when it first starts, not something the alias binding can override. A fully separate Scene object is the direct test of that theory - if this ALSO fails to fix retargeting, the caching is deeper than per-scene-instance and this whole approach needs rethinking.

String Property BridgePath = ".\\Data\\SFSE\\MantellaStarfield\\" Auto ; game-relative (same convention as CassiopeiaPapyrusExtender's own docs). Under MO2 this resolves to <MO2>\\overwrite\\SFSE\\MantellaStarfield\\; without MO2 to <Starfield>\\Data\\SFSE\\MantellaStarfield\\. Matches the C++ plugin's default BridgeDir.
String Property BridgeIni = "bridge" Auto
String Property NamesPath = ".\\Data\\SFSE\\MantellaStarfield\\" Auto ; see BridgePath
String Property NamesIni = "MantellaNames" Auto
Int Property Nonce = 0 Auto
Bool Property ConversationActive = False Auto
Bool Property WaitingForInput = False Auto
Bool Property IsAccumulating = False Auto
Bool Property IsRenaming = False Auto
String Property AccumulatedInput = "" Auto
String Property CurrentSpeaker = "Unknown" Auto
Actor Property CurrentSpeakerActor = None Auto
Actor Property RenameTargetActor = None Auto
Int Property ActivationKey = 0x47 Auto ; G key
Int Property ContinueKey = 0x54 Auto   ; T key
Int Property EndKey = 0x1B Auto        ; Escape key
Int Property RenameKey = 0x4E Auto     ; N key - rename NPC for Mantella
Int Property ActivateToggleKey = 0x6D Auto ; Numpad Minus (VK_SUBTRACT) - toggle NPC activation
Int Property FreeformTalkKey = 0x2E Auto ; Delete key (VK_DELETE) - open text input without crosshair targeting, addressed to the most recently activated roster NPC
Int Property VoiceRecordKey = 0x56 Auto ; V key (VK_V) - press and hold to record voice input. Was Numpad Plus (0x6B), but in-game diagnostic revealed a code=18 collision with ALT at the extender's key-translation layer - switched to a plain letter key, same proven-working category as ActivationKey/FreeformTalkKey/ActivateToggleKey, to sidestep that ambiguity entirely rather than chase a third-party translation bug we can't see into.
String Property LastActivationStatus = "" Auto ; dedupe repeated activation-result notifications

; --- Bored-event support ---
; Deliberately separate from ConversationActive/CurrentSpeakerActor rather
; than reusing them: ConversationActive also gates the G-key start/toggle
; branches in BSInputEvent, so a bored event borrowing it would briefly
; block the player from starting a real conversation, and would misroute a
; mid-bored-event G-press into the "accumulate input" flow instead of
; starting fresh. Bored events get their own lane end to end: their own
; [bored] Bridge.ini section (written by C++'s MaybeTriggerBoredEvent/
; PlayBoredEventQueue), their own active-state property, their own speaker
; property, and their own timer (aiTimerID==4, mirroring aiTimerID==1's
; scene-triggering logic but independent of it).
Bool Property BoredEventActive = False Auto
Actor Property BoredEventSpeakerActor = None Auto
String Property LastBoredNonce = "" Auto ; dedupe repeated bored_start signals
String Property LastVoiceTranscriptionNonce = "" Auto ; dedupe repeated [voice] transcription_ready signals
Actor Property AliasedActor1 = None Auto ; who currently occupies MantellaSpeakerAlias
Actor Property AliasedActor2 = None Auto ; who currently occupies MantellaSpeakerAlias2
Bool Property Timer1NeedsArm = False Auto ; set by StartConversationWithActor, consumed by aiTimerID==3's heartbeat to arm timer 1 - see StartConversationWithActor for why this replaced the racy Bridge.ini "type == start" check
Bool Property VoiceRecordingActive = False Auto ; tracks whether a press-and-hold voice recording is currently in flight, guards against double-starting
Int Property VoiceNonce = 0 Auto ; dedicated nonce counter for the [voice] Bridge.ini section, separate from the main Nonce used for [request] - same reasoning as [bored]/[freeform] having their own sections: keeps this channel from ever colliding with the request/response dedupe loop
Int Property LastUsedSceneNum = 1 Auto ; which scene (1 or 2) the most recent REAL NPC line used - "Player" lines reuse this directly rather than going through SelectSpeakerScene, since the player was never a legitimate scene-slot occupant (no ForceRefTo target) and letting a flaky FormID fallback resolve "who speaks a Player line" was the actual source of the observed scene-assignment inconsistency
; --- EXPERIMENT: scene-free delivery via ObjectReference.Say() ---
; DeliveryMode=say in MantellaStarfield_Config.ini [Experimental] makes each
; line play through speaker.Say(MantellaSayTopic, None, False, target)
; instead of starting MantellaScene/MantellaScene2. Everything upstream (LLM,
; TTS, wem, lip files, subtitle patch) is unchanged. Say() is a native
; Starfield function Bethesda's own quest scripts use (e.g. QF_MS06,
; QF_City_CY_RedTape03, QF_UCR01).
Topic Property MantellaSayTopic Auto ; fill in the CK with the topic that holds the scene's dialogue line (INFO xx000826)
Bool Property UseSayDelivery = False Auto ; set from Bridge.ini [settings] delivery on each load
Actor Property LastSayActor = None Auto ; previous NPC speaker in this exchange (scene or Say mode) - who the next NPC faces; cleared when the player speaks
String Property LastKeysVersion = "" Auto ; last Bridge.ini [keys] version applied - keys come from MantellaStarfield_Config.ini via the plugin, since property defaults here are baked into saves
String Property LastStatusMessage = "" Auto ; last Bridge.ini [status] message shown - cleared on load so the current status shows once per load
String Property PendingAutoSendInput = "" Auto ; text queued by ResolveAndSendPlayerInput when no conversation was active yet - flushed once WaitingForInput confirms C++ actually processed the fresh "start" request, not just once Papyrus's own ConversationActive flips (which happens synchronously, before C++ has necessarily seen anything)

Event OnInit()
    Debug.Trace("Mantella: Quest OnInit")
    RegisterForEvents()
    StartTimer(1.0, 3)
EndEvent

Function RegisterForEvents() global
    CassiopeiaPapyrusExtender.RegisterForNativeEvent("User:MantellaDialogueQuestScript", "BSInputEvent")
    CassiopeiaPapyrusExtender.RegisterForNativeEvent("User:MantellaDialogueQuestScript", "TextInputMenu_EndEditText")
    CassiopeiaPapyrusExtender.RegisterForNativeEvent("User:MantellaDialogueQuestScript", "TESLoadGameEvent")
    Debug.Trace("Mantella: Events registered")
EndFunction

Function TESLoadGameEvent() global
    Quest mantellaQuest = Game.GetFormFromFile(0x00000807, "MantellaStarfield.esp") as Quest
    If mantellaQuest == None
        Return
    EndIf
    User:MantellaDialogueQuestScript script = mantellaQuest as User:MantellaDialogueQuestScript
    If script == None
        Return
    EndIf
    RegisterForEvents()
    script.ConversationActive = False
    script.WaitingForInput = False
    script.IsAccumulating = False
    script.IsRenaming = False
    script.AccumulatedInput = ""
    script.CurrentSpeakerActor = None
    script.RenameTargetActor = None
    script.LastActivationStatus = ""
    script.BoredEventActive = False
    script.BoredEventSpeakerActor = None
    script.LastBoredNonce = ""
    script.Timer1NeedsArm = False
    script.VoiceRecordingActive = False
    script.LastVoiceTranscriptionNonce = ""
    script.AliasedActor1 = None
    script.AliasedActor2 = None
    script.LastUsedSceneNum = 1
    script.PendingAutoSendInput = ""
    script.LastSayActor = None
    script.LastKeysVersion = ""
    script.LastStatusMessage = ""
    If script.MantellaScene != None
        script.MantellaScene.Stop()
    EndIf
    If script.MantellaScene2 != None
        script.MantellaScene2.Stop()
    EndIf
    ; Nonce MUST be bumped here, same as every other Bridge.ini request-
    ; writer in this script - BridgeMonitorThread's C++ side only detects a
    ; NEW request by comparing nonce against the last one it saw. Without
    ; this, the nonce value never changes across a reload, so C++'s dedupe
    ; check silently skips this reinit request entirely: g_conversationActive
    ; (a plain in-memory C++ variable, unaffected by save/reload since the
    ; DLL process itself keeps running) would stay stuck at whatever it was
    ; before the reload, with no way to recover short of fully restarting
    ; the game. Confirmed via a real stuck-conversation-state test session.
    script.Nonce += 1
    CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "type", "reinit")
    CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "nonce", script.Nonce as String)
    Debug.Trace("Mantella: Re-registered and re-initialized on game load")
EndFunction

; Starts a conversation with an already-resolved Actor - shared by both the
; ActivationKey branch (crosshair/headtrack-resolved speaker) and the
; FreeformTalkKey branch (roster/FormID-resolved speaker) in BSInputEvent
; below. Extracted verbatim from the original ActivationKey "start new
; conversation" body so behavior is identical regardless of how the actor
; was found - same custom-name lookup, same location/time capture, same
; Bridge.ini request/nonce/type=start sequence.
Function StartConversationWithActor(User:MantellaDialogueQuestScript script, Actor speaker) global
    If speaker == None || speaker == Game.GetPlayer()
        Return
    EndIf
    String speakerName = "Unknown"
    ; Check MantellaNames.ini for custom name first
    String refIDHex = CassiopeiaPapyrusExtender.GetHexFormID(speaker as Form)
    String customName = CassiopeiaPapyrusExtender.ReadIni(script.NamesPath, script.NamesIni, "Names", refIDHex)
    If customName != ""
        speakerName = customName
    Else
        speakerName = CassiopeiaPapyrusExtender.GetReferenceName(speaker)
        If speakerName == ""
            Form baseForm = speaker.GetBaseObject()
            If baseForm != None
                speakerName = CassiopeiaPapyrusExtender.GetTESFullName(baseForm)
            EndIf
        EndIf
    EndIf
    If speakerName == ""
        speakerName = speaker.GetFormEditorID()
    EndIf
    If speakerName == ""
        speakerName = "Unknown"
    EndIf
    String locationName = "Unknown Location"
    Location currentLocation = Game.GetPlayer().GetCurrentLocation()
    If currentLocation != None
        locationName = CassiopeiaPapyrusExtender.GetTESFullName(currentLocation as Form)
        If locationName == ""
            locationName = "Unknown Location"
        EndIf
    EndIf
    Float localTime = Game.GetLocalTime()
    Int gameHour = localTime as Int
    Float gameDays = Game.GetRealHoursPassed() / 24.0
    CassiopeiaPapyrusExtender.RotateActor(speaker, speaker.GetAngleZ() + speaker.GetHeadingAngle(Game.GetPlayer()), 0.0)
    script.ConversationActive = True
    script.WaitingForInput = False
    script.IsAccumulating = False
    script.AccumulatedInput = ""
    script.CurrentSpeaker = speakerName
    script.CurrentSpeakerActor = speaker
    script.Nonce += 1
    Int speakerRefID = speaker.GetFormID()
    Debug.Trace("Mantella: Speaker GetFormID returned " + speakerRefID)
    Debug.Trace("Mantella: RefID=" + speakerRefID)
    CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "speaker", speakerName)
    CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "speaker_refid", speakerRefID as String)
    CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "location", locationName)
    CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "hour", gameHour as String)
    CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "gamedays", gameDays as String)
    CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "type", "start")
    CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "nonce", script.Nonce as String)
    CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "speaking", "active", "0")
    Debug.Notification("Mantella: Starting conversation with " + speakerName)
    ; Timer 1 gets armed by aiTimerID==3's heartbeat noticing Timer1NeedsArm
    ; below, not by calling StartTimer directly here - StartTimer is a
    ; self-only Papyrus function and cannot be called from a global
    ; function at all, not even via an explicit script.StartTimer()
    ; reference (confirmed by compiler: "Cannot access self-only function
    ; StartTimer declared in scriptobject"). Timer1NeedsArm is a plain
    ; Papyrus property, written only by Papyrus itself, so there's no
    ; cross-process race left the way there was with the original
    ; Bridge.ini "type == start" check (see that check's replacement in
    ; aiTimerID==3 for the full race explanation).
    script.Timer1NeedsArm = True
EndFunction

; Selects (and if needed, binds) the correct scene+alias slot for a given
; actor, so two NPCs can remain simultaneously present across the ongoing
; exchange instead of a single scene/alias pair being endlessly
; reassigned. Returns 1 (MantellaScene/MantellaSpeakerAlias), 2
; (MantellaScene2/MantellaSpeakerAlias2), or 0 if speaker is None. Only
; calls ForceRefTo when actually assigning someone NEW to a slot, not on
; every single line - an actor who already holds a slot keeps it across
; consecutive lines without redundant rebinding.
;
; NOT global - called directly from OnTimer's instance context, where
; bare self-property access is already this script's established pattern
; throughout OnTimer's body. Requires MantellaScene2/MantellaSpeakerAlias2
; to exist as a real second Scene (with its own alias) in Creation Kit
; before this does anything useful - if MantellaScene2 doesn't exist yet,
; this degrades to always returning 1 (the original single-scene
; behavior), so it's safe to deploy before the CK-side work is done.
Int Function SelectSpeakerScene(Actor speaker)
    If speaker == None
        Return 0
    EndIf

    ; TEMPORARY DIAGNOSTIC - shows exactly what this function believes at
    ; the moment of each decision: the incoming speaker, who currently
    ; occupies each slot, and which branch fired. Needed to distinguish a
    ; genuine Papyrus-side assignment inconsistency (this function
    ; returning a different slot for the same actor on different calls)
    ; from something happening downstream of Papyrus's decision entirely.
    String speakerName = CassiopeiaPapyrusExtender.GetReferenceName(speaker)
    String alias1Name = "None"
    If AliasedActor1 != None
        alias1Name = CassiopeiaPapyrusExtender.GetReferenceName(AliasedActor1)
    EndIf
    String alias2Name = "None"
    If AliasedActor2 != None
        alias2Name = CassiopeiaPapyrusExtender.GetReferenceName(AliasedActor2)
    EndIf

    If AliasedActor1 == speaker
        Debug.Trace("Mantella: SelectScene '" + speakerName + "' -> slot1 MATCH (slot1='" + alias1Name + "' slot2='" + alias2Name + "')")
        Return 1
    EndIf
    If AliasedActor2 != None && AliasedActor2 == speaker
        Debug.Trace("Mantella: SelectScene '" + speakerName + "' -> slot2 MATCH (slot1='" + alias1Name + "' slot2='" + alias2Name + "')")
        Return 2
    EndIf

    ; New speaker - assign to whichever slot is free, preferring slot 1.
    If AliasedActor1 == None
        AliasedActor1 = speaker
        MantellaSpeakerAlias.ForceRefTo(speaker)
        Debug.Trace("Mantella: SelectScene '" + speakerName + "' -> slot1 NEW (was empty)")
        Return 1
    ElseIf MantellaScene2 != None && MantellaSpeakerAlias2 != None && AliasedActor2 == None
        AliasedActor2 = speaker
        MantellaSpeakerAlias2.ForceRefTo(speaker)
        Debug.Trace("Mantella: SelectScene '" + speakerName + "' -> slot2 NEW (was empty, slot1='" + alias1Name + "')")
        Return 2
    EndIf

    ; Both slots occupied by two OTHER actors (a 3rd+ simultaneous
    ; speaker, or MantellaScene2 doesn't exist yet in CK) - reuse slot 1
    ; as a last resort, matching the pre-existing single-scene behavior
    ; rather than failing to speak at all.
    Debug.Trace("Mantella: SelectScene '" + speakerName + "' -> slot1 FALLBACK (both occupied: slot1='" + alias1Name + "' slot2='" + alias2Name + "')")
    AliasedActor1 = speaker
    MantellaSpeakerAlias.ForceRefTo(speaker)
    Return 1
EndFunction

; Returns whichever OTHER activated-roster actor currently occupies the
; scene slot different from the given speaker, if BOTH scene slots are
; occupied (a genuine two-NPC exchange) - otherwise returns the player,
; matching the original single-NPC/player-conversation behavior. Used to
; decide who a speaking NPC should visually face.
;
; The existing RotateActor call (present since before this session,
; correct for its original G-key player-conversation purpose) always
; targeted the player unconditionally, regardless of context - exactly
; why two NPCs in a bored/rechat exchange kept looking at the player
; instead of each other.
;
; Deliberately scoped to timer 4 (bored events) only, NOT timer 1 (G-key
; conversations) - a G-key conversation is fundamentally player-centric
; even if rechat later brings a second NPC in, and unconditionally
; switching that path to "face the other NPC" risks an NPC facing away
; from the player mid-reply to something the player actually typed. Bored
; events are NPC-originated from the start, where "face each other" is
; unambiguously correct, and every real test tonight has exercised this
; path specifically.
Actor Function GetFacingTarget(Actor speaker)
    ; Whoever spoke the previous line of this exchange comes first.
    If LastSayActor != None && LastSayActor != speaker
        Return LastSayActor
    EndIf
    If AliasedActor1 != None && AliasedActor2 != None
        If speaker == AliasedActor1
            Return AliasedActor2
        ElseIf speaker == AliasedActor2
            Return AliasedActor1
        EndIf
    EndIf
    ; First line of an idle chat: only the opener has a scene slot so far,
    ; which used to fall through to the player. Face the nearest other
    ; activated NPC instead (the one they're starting a chat with).
    Actor partner = NearestOtherActivatedActor(speaker)
    If partner != None
        Return partner
    EndIf
    Return Game.GetPlayer()
EndFunction

; Nearest activated-roster NPC to akSpeaker, excluding akSpeaker, within
; conversation range (about 20 m). None if there isn't one.
Actor Function NearestOtherActivatedActor(Actor akSpeaker)
    String countStr = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "freeform", "count")
    If countStr == "" || countStr == "0" || akSpeaker == None
        Return None
    EndIf
    Int rosterSize = countStr as Int
    Actor nearest = None
    Float nearestDistance = 1500.0
    Int i = 0
    While i < rosterSize
        String idStr = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "freeform", "formid_" + i)
        If idStr != "" && idStr != "0"
            Actor candidate = Game.GetForm(idStr as Int) as Actor
            If candidate != None && candidate != akSpeaker
                Float d = candidate.GetDistance(akSpeaker)
                If d < nearestDistance
                    nearest = candidate
                    nearestDistance = d
                EndIf
            EndIf
        EndIf
        i += 1
    EndWhile
    Return nearest
EndFunction

; Resolves who a fresh (no conversation yet active) player input should
; go to, in priority order:
;   1. Crosshair/headtrack target, IF they're an activated roster NPC -
;      same targeting pattern RenameKey/ActivateToggleKey already use,
;      but only honored here if the actor is actually activated, so this
;      can't be used to talk to someone who was never opted in.
;   2. Name match in inputText against the roster (so typing/saying
;      "Sarah, ..." correctly targets her even if she's not nearest or
;      not the one you're looking at).
;   3. Nearest-by-distance, same approximation FreeformTalkKey already
;      uses.
; All three checked in a single pass over the [freeform] roster rather
; than looping it three times.
;
; Name match uses CassiopeiaPapyrusExtender.FindStr (Starfield's base
; Papyrus has no StringUtil script at all, unlike Skyrim/FO4 - confirmed
; via a real compile error), which is case-sensitive - worth
; confirming this in practice (e.g. "sarah" typed lowercase against a
; roster name "Sarah Morgan" won't match). Not addressed here since it's
; a refinement, not a structural requirement.
Actor Function ResolveTargetFromRosterAndText(User:MantellaDialogueQuestScript script, String inputText) global
    String freeformCount = CassiopeiaPapyrusExtender.ReadIni(script.BridgePath, script.BridgeIni, "freeform", "count")
    If freeformCount == "" || freeformCount == "0"
        Return None
    EndIf
    Int rosterSize = freeformCount as Int

    Actor crosshairTarget = None
    ObjectReference crosshairRef = CassiopeiaPapyrusExtender.GetCrosshairRef()
    If crosshairRef != None
        crosshairTarget = crosshairRef as Actor
    EndIf
    If crosshairTarget == None
        ObjectReference headTrack = CassiopeiaPapyrusExtender.GetHeadTrackTarget(Game.GetPlayer())
        If headTrack != None
            crosshairTarget = headTrack as Actor
        EndIf
    EndIf
    If crosshairTarget == Game.GetPlayer()
        crosshairTarget = None
    EndIf

    Actor crosshairMatchActor = None
    Actor nameMatchActor = None
    Actor nearestActor = None
    Float nearestDistance = 0.0

    Int index = 0
    While index < rosterSize
        String formIdStr = CassiopeiaPapyrusExtender.ReadIni(script.BridgePath, script.BridgeIni, "freeform", "formid_" + index)
        If formIdStr != "" && formIdStr != "0"
            Int formId = formIdStr as Int
            Actor candidate = Game.GetForm(formId) as Actor
            If candidate != None
                If crosshairTarget != None && candidate == crosshairTarget
                    crosshairMatchActor = candidate
                EndIf
                String candidateName = CassiopeiaPapyrusExtender.GetReferenceName(candidate)
                If nameMatchActor == None && candidateName != "" && CassiopeiaPapyrusExtender.FindStr(inputText, candidateName) >= 0
                    nameMatchActor = candidate
                EndIf
                Float candidateDistance = candidate.GetDistance(Game.GetPlayer())
                If nearestActor == None || candidateDistance < nearestDistance
                    nearestActor = candidate
                    nearestDistance = candidateDistance
                EndIf
            EndIf
        EndIf
        index += 1
    EndWhile

    If crosshairMatchActor != None
        Return crosshairMatchActor
    EndIf
    If nameMatchActor != None
        Return nameMatchActor
    EndIf
    Return nearestActor
EndFunction

; Shared submit handler for BOTH the G-key text-input path and the voice
; transcription path (aiTimerID==3) - previously voice had its own,
; stricter, silently-discarding gate (required ConversationActive already
; true, or the transcription was just thrown away with "No active
; conversation to speak to"). Folding both into one function means voice
; gets the exact same "resolve a target if none is active yet" behavior
; text input now has, instead of being a second, incompletely-fixed copy
; of the same ceremony problem.
Function ResolveAndSendPlayerInput(User:MantellaDialogueQuestScript script, String inputText) global
    If inputText == ""
        Return
    EndIf
    script.ClearHeads() ; the player just spoke - let heads go back to the player
    script.LastSayActor = None ; the player just spoke - the first reply should face the player

    If script.ConversationActive
        ; Already talking to someone. The plugin picks who answers THIS
        ; message (an NPC addressed by name, else the activated NPC under
        ; the crosshair, else the current partner), so pass the crosshair
        ; target along. FormID written signed, same as GetFormID() gives.
        Int crosshairRefID = 0
        ObjectReference sendCrosshair = CassiopeiaPapyrusExtender.GetCrosshairRef()
        If sendCrosshair != None && (sendCrosshair as Actor) != None && sendCrosshair != Game.GetPlayer()
            crosshairRefID = sendCrosshair.GetFormID()
        EndIf
        script.Nonce += 1
        CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "crosshair_refid", crosshairRefID as String)
        CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "player_input", inputText)
        CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "type", "player_input")
        CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "nonce", script.Nonce as String)
        script.WaitingForInput = False
        Debug.Notification("Mantella: Sent!")
        Return
    EndIf

    Actor resolvedTarget = ResolveTargetFromRosterAndText(script, inputText)
    If resolvedTarget == None
        Debug.Notification("Mantella: No activated NPC available - press Numpad Minus on someone first")
        Return
    EndIf

    ; Stash the text and start fresh - flushed by aiTimerID==3 once
    ; WaitingForInput confirms C++ actually processed the start request.
    ; See PendingAutoSendInput's own property comment for why this can't
    ; just check ConversationActive instead.
    script.PendingAutoSendInput = inputText
    StartConversationWithActor(script, resolvedTarget)
EndFunction

Function BSInputEvent(Int aiKeyCode, String asControlName, String asFriendlyName, Bool bPressed, Float afHeldTime) global
    Quest mantellaQuest = Game.GetFormFromFile(0x00000807, "MantellaStarfield.esp") as Quest
    If mantellaQuest == None
        Return
    EndIf
    User:MantellaDialogueQuestScript script = mantellaQuest as User:MantellaDialogueQuestScript
    If script == None
        Return
    EndIf

    ; TEMPORARY DIAGNOSTIC - targeted at EndKey (Escape) only, unlike the
    ; earlier full KeyEcho which fired for every key and flooded the
    ; screen. Fires on BOTH press and release, unconditionally (before any
    ; ConversationActive gating), so we can directly see whether Escape is
    ; ever reaching this event without a real physical press - same class
    ; of issue already confirmed on this machine for Alt/Numpad Plus
    ; (background software sending phantom key events). If this notification
    ; ever appears without you touching Escape, that's the confirmation.
    ; Remove once resolved.
    If aiKeyCode == script.EndKey
        Debug.Trace("Mantella: EndKey event pressed=" + bPressed as String)
    EndIf

    ; Voice-record key release - checked before the bPressed guard below,
    ; for the same structural reason EndKey is: this is the one other key
    ; in this script that needs BOTH edges (press starts recording, release
    ; stops it), whereas every other keybind here only ever cares about
    ; key-down. CHIM's own implementation gets both edges for free since it
    ; has separate native OnKeyDown/OnKeyUp events; this script only gets
    ; one unified event with a bPressed flag, so this is the carve-out that
    ; makes the release edge visible at all.
    ;
    ; This is a BACKUP stop signal, not the primary one - the actual C++
    ; recording thread independently polls raw Windows key state
    ; (GetAsyncKeyState) directly, the same way CHIM's VoiceRecordThread
    ; does, so the real stop timing is immediate and doesn't depend on this
    ; event round-tripping through Bridge.ini at all. This signal exists
    ; mainly so C++ has an authoritative "the key is definitely up now"
    ; confirmation, and as the only stop path at all if direct key-state
    ; polling isn't available for some reason.
    If aiKeyCode == script.VoiceRecordKey && !bPressed
        If script.VoiceRecordingActive
            script.VoiceRecordingActive = False
            script.VoiceNonce += 1
            CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "voice", "type", "stop_recording")
            CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "voice", "nonce", script.VoiceNonce as String)
        EndIf
        Return
    EndIf

    If !bPressed
        Return
    EndIf

    ; End-conversation Escape press is handled HERE, before the general
    ; menu-open guard below, deliberately - not folded into the main
    ; If/ElseIf chain further down like every other key. Escape is
    ; Starfield's default PauseMenu keybind, so IsMenuOpen("PauseMenu")
    ; (or possibly some other menu state) can plausibly already read true
    ; by the time this native callback fires for the very same keypress -
    ; exact hook-vs-vanilla-input ordering isn't something confirmable from
    ; Papyrus source alone. If that guard ran first, it would return before
    ; ever reaching the original EndKey branch, leaving ConversationActive
    ; stuck True with no clean "end" ever sent to Bridge.ini. Reproduced
    ; and confirmed this session: this is what caused (a) bored events
    ; permanently blocked ("conversation active" forever), and very likely
    ; (b) G intermittently doing nothing at all - with ConversationActive
    ; stuck True but WaitingForInput False, NONE of the three G-key
    ; branches below match (not "start new" - blocked by the stuck flag;
    ; not "open text box" - needs WaitingForInput; not "send text" - needs
    ; IsAccumulating), so the whole chain silently falls through with no
    ; notification and no text box.
    ;
    ; Ending a conversation should always succeed regardless of what menu
    ; state incidentally coincides with the same keypress, so this
    ; deliberately bypasses the guard rather than trying to prove which
    ; specific menu was the culprit - that makes the fix robust even
    ; without knowing the exact mechanism, since it structurally can't be
    ; blocked by ANY momentarily-open menu once ConversationActive is true.
    ; Guard now also catches IsAccumulating alone (ConversationActive
    ; still False) - a real bug found via a stuck-G-key test: the new
    ; unified G-key open-branch sets IsAccumulating=True BEFORE any
    ; conversation exists (ConversationActive only flips True later, once
    ; text is actually submitted). If Escape was pressed after opening
    ; input but before ever submitting, the old ConversationActive-only
    ; guard skipped this whole handler entirely, leaving IsAccumulating
    ; stuck True forever - which then permanently blocked the G-key open
    ; branch too (it requires !IsAccumulating), with zero notification
    ; and no text box ever appearing again until a game restart.
    If aiKeyCode == script.EndKey && (script.ConversationActive || script.IsAccumulating)
        ; Esc while typing only cancels the message; Esc again (not typing)
        ; ends the conversation. Was: Esc in the text box ended everything.
        If script.IsAccumulating
            script.IsAccumulating = False
            script.AccumulatedInput = ""
            script.PendingAutoSendInput = ""
            If script.ConversationActive
                script.WaitingForInput = True ; G opens a fresh text box
                Debug.Notification("Mantella: Message cancelled - G to type, Esc to end")
            Else
                Debug.Notification("Mantella: Input cancelled")
            EndIf
        ElseIf script.ConversationActive
            script.ConversationActive = False
            script.WaitingForInput = False
            script.IsAccumulating = False
            script.AccumulatedInput = ""
            script.ClearHeads()
            script.CurrentSpeakerActor = None
            script.PendingAutoSendInput = ""
            If script.MantellaScene != None
                script.MantellaScene.Stop()
            EndIf
            If script.MantellaScene2 != None
                script.MantellaScene2.Stop()
            EndIf
            script.AliasedActor1 = None
            script.AliasedActor2 = None
            script.LastUsedSceneNum = 1
            script.LastSayActor = None
            script.Nonce += 1
            CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "type", "end")
            CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "nonce", script.Nonce as String)
            Debug.Notification("Mantella: Conversation ended")
        EndIf
        Return
    EndIf

    If CassiopeiaPapyrusExtender.IsMenuOpen("PauseMenu") || CassiopeiaPapyrusExtender.IsMenuOpen("ContainerMenu") || CassiopeiaPapyrusExtender.IsMenuOpen("InventoryMenu") || CassiopeiaPapyrusExtender.IsMenuOpen("DialogueMenu") || CassiopeiaPapyrusExtender.IsMenuOpen("TextInputMenu")
        Return
    EndIf

    ; N key â€” rename targeted NPC for Mantella
    If aiKeyCode == script.RenameKey && !script.ConversationActive && !script.IsRenaming
        Actor renameTarget = None
        ObjectReference crosshairRef = CassiopeiaPapyrusExtender.GetCrosshairRef()
        If crosshairRef != None
            renameTarget = crosshairRef as Actor
        EndIf
        If renameTarget == None
            ObjectReference headTrack = CassiopeiaPapyrusExtender.GetHeadTrackTarget(Game.GetPlayer())
            If headTrack != None
                renameTarget = headTrack as Actor
            EndIf
        EndIf
        If renameTarget == None || renameTarget == Game.GetPlayer()
            Debug.Notification("Mantella: No NPC targeted for rename")
            Return
        EndIf
        script.RenameTargetActor = renameTarget
        script.IsRenaming = True
        String currentName = CassiopeiaPapyrusExtender.GetReferenceName(renameTarget)
        CassiopeiaPapyrusExtender.OpenTextInputMenu("Mantella: Rename NPC", "Current: " + currentName)
        Return
    EndIf

    ; Numpad Minus â€” toggle AI activation for targeted NPC. Session-only roster
    ; managed entirely on the C++ side (main.cpp g_activatedNpcs); this
    ; just resolves the target and requests the toggle. Deliberately does
    ; NOT block on WaitingForInput/IsAccumulating the way the G-key branches
    ; do - toggling a *different* NPC's activation while mid-conversation
    ; with someone else is reasonable. Revisit if that feels wrong in
    ; practice.
    If aiKeyCode == script.ActivateToggleKey && !script.ConversationActive
        Actor toggleTarget = None
        ObjectReference crosshairRef2 = CassiopeiaPapyrusExtender.GetCrosshairRef()
        If crosshairRef2 != None
            toggleTarget = crosshairRef2 as Actor
        EndIf
        If toggleTarget == None
            ObjectReference headTrack2 = CassiopeiaPapyrusExtender.GetHeadTrackTarget(Game.GetPlayer())
            If headTrack2 != None
                toggleTarget = headTrack2 as Actor
            EndIf
        EndIf
        If toggleTarget == None || toggleTarget == Game.GetPlayer()
            Debug.Notification("Mantella: No NPC targeted - look at an NPC and press Numpad Minus")
            Return
        EndIf
        Int toggleRefID = toggleTarget.GetFormID()
        script.Nonce += 1
        CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "speaker_refid", toggleRefID as String)
        CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "type", "toggle_activate")
        CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "request", "nonce", script.Nonce as String)
        Debug.Notification("Mantella: Toggling activation...")
        Return
    EndIf

    If aiKeyCode == script.ActivationKey && !script.IsAccumulating && (!script.ConversationActive || script.WaitingForInput)
        ; Opens text input regardless of whether a conversation is
        ; already active - resolution of WHO this goes to now happens at
        ; submit time (see ResolveAndSendPlayerInput), not here. This
        ; replaces the old "!ConversationActive -> crosshair-resolve and
        ; start immediately" branch entirely: crosshair targeting is no
        ; longer required just to open input.
        If script.ConversationActive
            If script.MantellaScene != None
                script.MantellaScene.Stop()
            EndIf
            If script.MantellaScene2 != None
                script.MantellaScene2.Stop()
            EndIf
        EndIf
        script.IsAccumulating = True
        script.AccumulatedInput = ""
        script.WaitingForInput = False
        String talkPromptTitle = "Talk"
        If script.ConversationActive
            talkPromptTitle = "Talk to " + script.CurrentSpeaker
        EndIf
        CassiopeiaPapyrusExtender.OpenTextInputMenu(talkPromptTitle, "Press T to add more")

    ElseIf aiKeyCode == script.FreeformTalkKey && !script.ConversationActive
        ; UNCHANGED - kept as an explicit fast path: nearest activated
        ; NPC, immediate start, no typing delay. Not folded into the
        ; unified flow above since it's a genuinely different, still-
        ; useful shape (skip typing entirely, just start talking to
        ; whoever's closest).
        String freeformCount = CassiopeiaPapyrusExtender.ReadIni(script.BridgePath, script.BridgeIni, "freeform", "count")
        If freeformCount == "" || freeformCount == "0"
            Debug.Notification("Mantella: No NPCs activated - press Numpad Minus on someone first")
            Return
        EndIf
        Int freeformRosterSize = freeformCount as Int
        Actor freeformNearestActor = None
        Float freeformNearestDistance = 0.0
        Int freeformIndex = 0
        While freeformIndex < freeformRosterSize
            String freeformFormIdStr = CassiopeiaPapyrusExtender.ReadIni(script.BridgePath, script.BridgeIni, "freeform", "formid_" + freeformIndex)
            If freeformFormIdStr != "" && freeformFormIdStr != "0"
                Int freeformFormId = freeformFormIdStr as Int
                Actor freeformCandidate = Game.GetForm(freeformFormId) as Actor
                If freeformCandidate != None
                    Float freeformCandidateDistance = freeformCandidate.GetDistance(Game.GetPlayer())
                    If freeformNearestActor == None || freeformCandidateDistance < freeformNearestDistance
                        freeformNearestActor = freeformCandidate
                        freeformNearestDistance = freeformCandidateDistance
                    EndIf
                EndIf
            EndIf
            freeformIndex += 1
        EndWhile
        If freeformNearestActor == None
            Debug.Notification("Mantella: No activated NPC could be resolved")
            Return
        EndIf
        StartConversationWithActor(script, freeformNearestActor)

    ElseIf aiKeyCode == script.VoiceRecordKey
        ; Press-and-hold voice input. Deliberately NOT gated on
        ; !script.ConversationActive the way FreeformTalkKey is above -
        ; voice input should work equally well to start a fresh
        ; conversation or to send a follow-up reply mid-conversation,
        ; matching CHIM's own OnKeyDown, which has no such restriction
        ; either. Only guards against double-starting if a recording is
        ; already in flight (e.g. a stray repeated key-down event while
        ; still held).
        If !script.VoiceRecordingActive
            script.VoiceRecordingActive = True
            script.VoiceNonce += 1
            CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "voice", "type", "start_recording")
            CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "voice", "keycode", script.VoiceRecordKey as String)
            CassiopeiaPapyrusExtender.WriteIni(script.BridgePath, script.BridgeIni, "voice", "nonce", script.VoiceNonce as String)
            Debug.Notification("Mantella: recording...")
        EndIf

    ElseIf aiKeyCode == script.ActivationKey && script.IsAccumulating
        ; Submit - routes through the shared resolver instead of assuming
        ; a conversation is already active. IsAccumulating/AccumulatedInput
        ; reset UNCONDITIONALLY now, not just inside the "had text" case -
        ; a second real bug found via testing: submitting with nothing
        ; typed (G to open, G again with no input) left the old code's
        ; If-guarded reset unreached, IsAccumulating stuck True forever,
        ; which permanently blocked the open-input branch (requires
        ; !IsAccumulating) on every subsequent G-press - same class of
        ; "stuck accumulating state, no notification, G silently does
        ; nothing" symptom as the earlier Escape-while-accumulating bug,
        ; but reachable through G alone with no Escape involved at all.
        String submittedInput = script.AccumulatedInput
        script.AccumulatedInput = ""
        script.IsAccumulating = False
        If submittedInput != ""
            Debug.Trace("Mantella: Player said: " + submittedInput)
            ResolveAndSendPlayerInput(script, submittedInput)
        EndIf

    ElseIf aiKeyCode == script.ContinueKey && script.IsAccumulating
        ; ConversationActive requirement removed - IsAccumulating can now
        ; be true before a conversation exists.
        CassiopeiaPapyrusExtender.OpenTextInputMenu("Talk (adding more)", "Press T again for more, G to send all")
    EndIf
    ; EndKey/ConversationActive handling lives at the top of this function
    ; now, before the menu-open guard - see the comment there. Removed from
    ; here to avoid two competing code paths for the same case.
EndFunction

; EXPERIMENT: deliver one line with Say() instead of a scene. The speaker
; addresses whoever spoke the previous line of this exchange (an NPC-to-NPC
; rechat), otherwise akDefaultTarget (the player). Logs whether the engine
; actually started talking, since a rejected Say() fails silently.
Function DeliverLineWithSay(Actor akSpeaker, ObjectReference akDefaultTarget)
    If akSpeaker == None
        Return
    EndIf
    ObjectReference target = akDefaultTarget
    If LastSayActor != None && LastSayActor != akSpeaker
        target = LastSayActor
    EndIf
    If target != None
        CassiopeiaPapyrusExtender.RotateActor(akSpeaker, akSpeaker.GetAngleZ() + akSpeaker.GetHeadingAngle(target), 0.0)
    EndIf
    akSpeaker.Say(MantellaSayTopic, None, False, target)
    AimHeads(akSpeaker, target)
    LastSayActor = akSpeaker
    Utility.Wait(0.3)
    Bool talking = akSpeaker.IsTalking()
    Debug.Trace("Mantella: Say delivery - speaker=" + CassiopeiaPapyrusExtender.GetReferenceName(akSpeaker) + " target=" + CassiopeiaPapyrusExtender.GetReferenceName(target) + " IsTalking=" + talking)
    If !talking
        Debug.Notification("Mantella: Say() did not start speech for " + CassiopeiaPapyrusExtender.GetReferenceName(akSpeaker))
    EndIf
EndFunction

; Points heads, not just bodies. RotateActor turns the body, but the scene's
; head-tracking kept snapping heads back to the player. SetLookAt overrides
; that: the speaker looks at who they're answering, and an NPC being
; answered looks back at the speaker. Called after the scene/Say starts so
; the scene's own setup can't overwrite it.
Function AimHeads(Actor akSpeaker, ObjectReference akTarget)
    If akSpeaker == None || akTarget == None
        Return
    EndIf
    akSpeaker.SetLookAt(akTarget, False)
    Actor listener = akTarget as Actor
    If listener != None && listener != Game.GetPlayer()
        listener.SetLookAt(akSpeaker, False)
    EndIf
EndFunction

; Hands head-tracking back to the engine for everyone this conversation
; may have aimed. Call BEFORE the actor fields are cleared.
Function ClearHeads()
    If AliasedActor1 != None
        AliasedActor1.ClearLookAt()
    EndIf
    If AliasedActor2 != None
        AliasedActor2.ClearLookAt()
    EndIf
    If LastSayActor != None
        LastSayActor.ClearLookAt()
    EndIf
    If CurrentSpeakerActor != None
        CurrentSpeakerActor.ClearLookAt()
    EndIf
EndFunction

; Reads one resolved key code from Bridge.ini [keys], keeping the current
; value if the entry is missing or not a positive number.
Int Function ReadKeyOr(String asKey, Int aiCurrent)
    String value = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "keys", asKey)
    If value == ""
        Return aiCurrent
    EndIf
    Int code = value as Int
    If code <= 0
        Return aiCurrent
    EndIf
    Return code
EndFunction

Event OnTimer(Int aiTimerID)
    If aiTimerID == 1
        If !ConversationActive
            Return
        EndIf
        String currentType = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "request", "type")
        If currentType == "await_input"
            If !WaitingForInput && !IsAccumulating
                If MantellaScene != None
                    MantellaScene.Stop()
                EndIf
                If MantellaScene2 != None
                    MantellaScene2.Stop()
                EndIf
                WaitingForInput = True
                Debug.Notification("Mantella: Press G to speak")
                Debug.Trace("Mantella: await_input detected, waiting for G key")
            EndIf
        Else
            String speakingActive = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "speaking", "active")
            String wemReady = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "speaking", "wem_ready")
            If speakingActive == "1" && wemReady == "1" && CurrentSpeakerActor != None
                String durationStr = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "speaking", "duration")
                Float duration = durationStr as Float
                If duration <= 0.0
                    duration = 2.0
                EndIf

                ; Resolve THIS line's actual speaker, not just whoever the
                ; conversation originally started with. speaker_name/
                ; speaker_formid are both "" for ordinary single-NPC turns,
                ; in which case we fall straight back to CurrentSpeakerActor
                ; - identical to old behavior.
                ;
                ; PRIMARY: resolve by FormID via Game.GetForm(), same
                ; confirmed-working approach the bored-event fix established
                ; earlier this session. The comment that used to be here
                ; ("CassiopeiaPapyrusExtender has no FormID->Form reverse
                ; lookup") was correct when originally written but is now
                ; stale - Game.GetForm() is a base Papyrus function, not
                ; something CassiopeiaPapyrusExtender needed to provide, and
                ; it was confirmed working during that fix. Needed here for
                ; the same reason it was needed there: names captured via
                ; C++'s GetDisplayFullName() aren't guaranteed to match what
                ; GetFormsByTESFullName searches against. Confirmed via a
                ; real in-game rechat test that this exact bug affects
                ; per-line retargeting too, not just bored-event start - the
                ; symptom was a second NPC's voice playing while the first
                ; NPC's character model kept its mouth moving, since
                ; retargeting silently failed and fell back to whoever was
                ; already targeted.
                Actor lineSpeaker = CurrentSpeakerActor
                String lineSpeakerFormIdStr = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "speaking", "speaker_formid")
                Bool lineSpeakerResolved = False
                If lineSpeakerFormIdStr != "" && lineSpeakerFormIdStr != "0"
                    Int lineSpeakerFormId = lineSpeakerFormIdStr as Int
                    Actor lineSpeakerByFormId = Game.GetForm(lineSpeakerFormId) as Actor
                    If lineSpeakerByFormId != None
                        lineSpeaker = lineSpeakerByFormId
                        lineSpeakerResolved = True
                    EndIf
                EndIf

                ; FALLBACK: name-based lookup, only tried if FormID
                ; resolution didn't work (missing field, or GetForm came
                ; back empty/non-Actor for some reason). Unchanged from the
                ; original implementation.
                String lineSpeakerName = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "speaking", "speaker_name")
                If !lineSpeakerResolved && lineSpeakerName != ""
                    Form[] candidateForms = CassiopeiaPapyrusExtender.GetFormsByTESFullName(lineSpeakerName)
                    Bool foundMatch = False
                    Int candidateIndex = 0
                    While candidateIndex < candidateForms.Length && !foundMatch
                        Actor candidateActor = candidateForms[candidateIndex] as Actor
                        If candidateActor != None
                            lineSpeaker = candidateActor
                            foundMatch = True
                        EndIf
                        candidateIndex += 1
                    EndWhile
                    If !foundMatch
                        Debug.Trace("Mantella: speaker_name '" + lineSpeakerName + "' did not resolve to an Actor (" + candidateForms.Length + " candidate form(s) checked) - falling back to CurrentSpeakerActor")
                    EndIf
                EndIf

                If UseSayDelivery && MantellaSayTopic != None
                    DeliverLineWithSay(lineSpeaker, Game.GetPlayer())
                Else
                ; Face whoever spoke the previous line of this exchange (an
                ; NPC answering another NPC), or the player if the player
                ; spoke last - same rule as DeliverLineWithSay. Was always
                ; the player, so NPCs replying to each other faced the player.
                ObjectReference sceneFacing = Game.GetPlayer()
                If LastSayActor != None && LastSayActor != lineSpeaker
                    sceneFacing = LastSayActor
                EndIf
                CassiopeiaPapyrusExtender.RotateActor(lineSpeaker, lineSpeaker.GetAngleZ() + lineSpeaker.GetHeadingAngle(sceneFacing), 0.0)
                LastSayActor = lineSpeaker
                ; Selects/binds the correct SCENE+alias slot for THIS
                ; line's speaker - two NPCs can now stay simultaneously
                ; present across the exchange, each in their own Scene
                ; object, instead of one scene/alias being endlessly
                ; reassigned. Degrades safely to the original single-scene
                ; behavior if MantellaScene2 doesn't exist yet in Creation
                ; Kit (SelectSpeakerScene always returns 1 in that case).
                ;
                ; "Player" lines are deliberately excluded from this
                ; entirely - the player was never a legitimate
                ; ForceRefTo/scene-slot target (there's no real actor to
                ; bind), and C++'s FormID resolution for a Player line
                ; falls back through a chain that isn't guaranteed stable
                ; line-to-line. Feeding that into SelectSpeakerScene was
                ; the actual source of an observed scene-assignment
                ; inconsistency, not a bug worth chasing further - a
                ; Player line just reuses whichever scene the most recent
                ; real NPC line used, since nothing is watching to see
                ; whose face specifically "speaks" simulated player text
                ; anyway.
                Int targetSceneNum = 0
                If lineSpeakerName == "Player"
                    targetSceneNum = LastUsedSceneNum
                Else
                    targetSceneNum = SelectSpeakerScene(lineSpeaker)
                    LastUsedSceneNum = targetSceneNum
                EndIf
                Scene targetScene = None
                If targetSceneNum == 1
                    targetScene = MantellaScene
                ElseIf targetSceneNum == 2
                    targetScene = MantellaScene2
                EndIf

                ; ONLY stop the TARGET scene, not the other one -
                ; experimental variant of the original "stop both"
                ; approach. Testing whether the voice-type caching issue
                ; this whole two-scene approach exists to investigate is
                ; itself triggered by stopping a scene right before a
                ; DIFFERENT scene starts, versus letting both scenes stay
                ; in a started state concurrently, each only ever
                ; restarted by its own speaker's next line. Real risk,
                ; not yet confirmed either way: if Mantella's phase setup
                ; loops/holds rather than playing once and idling, the
                ; untouched scene could keep replaying its last line's
                ; audio in the background instead of the wrong-face bug -
                ; a different, also-worth-noticing failure mode if it
                ; happens.
                If targetScene != None
                    targetScene.Stop()
                    Utility.Wait(0.15)
                EndIf

                If targetScene != None && lineSpeaker != None
                    targetScene.ForceStart()
                    AimHeads(lineSpeaker, sceneFacing)
                    ; TEMPORARY DIAGNOSTIC - shows the REQUESTED speaker
                    ; (lineSpeakerName, from Bridge.ini), the ACTUALLY-
                    ; RESOLVED actor's real in-game name, and which scene
                    ; slot was used. If requested/resolved ever show
                    ; DIFFERENT names, that's a real Papyrus-side
                    ; resolution bug still fixable in code. If they always
                    ; match but the wrong character's mouth still visibly
                    ; moves in-game even with a fully separate Scene
                    ; object per speaker, that's strong evidence the
                    ; caching this whole experiment is testing runs deeper
                    ; than per-scene-instance.
                    String resolvedActorName = CassiopeiaPapyrusExtender.GetReferenceName(lineSpeaker)
                    Debug.Trace("Mantella: targeting requested='" + lineSpeakerName + "' resolved='" + resolvedActorName + "' scene=" + targetSceneNum as String)
                    Debug.Trace("Mantella: Scene started for " + CurrentSpeaker + " duration=" + duration + " lineSpeakerName=" + lineSpeakerName + " scene=" + targetSceneNum as String)
                Else
                    Debug.Trace("Mantella: Could not start scene - scene or actor is None")
                EndIf
                EndIf ; UseSayDelivery
                CassiopeiaPapyrusExtender.WriteIni(BridgePath, BridgeIni, "speaking", "active", "0")
                CassiopeiaPapyrusExtender.WriteIni(BridgePath, BridgeIni, "speaking", "wem_ready", "0")
                StartTimer(duration, 2)
            EndIf
        EndIf
        StartTimer(0.5, 1)
    ElseIf aiTimerID == 2
        If MantellaScene != None
            MantellaScene.Stop()
        EndIf
        If MantellaScene2 != None
            MantellaScene2.Stop()
        EndIf
        Debug.Trace("Mantella: Scene(s) stopped after voiceline")
    ElseIf aiTimerID == 3
        RegisterForEvents()
        String currentType = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "request", "type")
        If currentType == "reinit"
            CassiopeiaPapyrusExtender.WriteIni(BridgePath, BridgeIni, "request", "type", "idle")
            Debug.Trace("Mantella: Reinit flag cleared, system ready")
        EndIf
        ; Was: If currentType == "start" && ConversationActive - replaced
        ; because that read a transient Bridge.ini value that C++'s
        ; BridgeMonitorThread can overwrite (start -> await_input) within
        ; its own independent 500ms poll cycle, before this 0.5s heartbeat
        ; ever gets a chance to see "start". Confirmed in-game twice: a
        ; conversation started and progressed correctly on the C++ side but
        ; timer 1 never got armed, so "Press G to speak" never appeared and
        ; the conversation sat idle until Escape. Timer1NeedsArm is a plain
        ; Papyrus property, set synchronously by StartConversationWithActor
        ; and only ever written by Papyrus itself, so there's no longer
        ; anything racing to overwrite it before this check runs.
        If Timer1NeedsArm && ConversationActive
            Timer1NeedsArm = False
            StartTimer(0.5, 1)
        EndIf

        ; Keybinds from MantellaStarfield_Config.ini [Keys]. The plugin
        ; resolves them and writes Bridge.ini [keys] once per game launch;
        ; re-applied after every load since LastKeysVersion is cleared there.
        String keysVersion = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "keys", "version")
        If keysVersion != "" && keysVersion != LastKeysVersion
            LastKeysVersion = keysVersion
            UseSayDelivery = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "settings", "delivery") == "say"
            If UseSayDelivery && MantellaSayTopic == None
                Debug.Notification("Mantella: DeliveryMode=say but MantellaSayTopic isn't filled in the CK - using scenes")
            ElseIf UseSayDelivery
                Debug.Notification("Mantella: experimental Say() delivery ON")
            EndIf
            ActivationKey = ReadKeyOr("talk", ActivationKey)
            ContinueKey = ReadKeyOr("continue", ContinueKey)
            EndKey = ReadKeyOr("end", EndKey)
            RenameKey = ReadKeyOr("rename", RenameKey)
            ActivateToggleKey = ReadKeyOr("activate", ActivateToggleKey)
            FreeformTalkKey = ReadKeyOr("nearest", FreeformTalkKey)
            VoiceRecordKey = ReadKeyOr("voice", VoiceRecordKey)
            Debug.Trace("Mantella: keys applied - talk=" + ActivationKey + " continue=" + ContinueKey + " end=" + EndKey + " rename=" + RenameKey + " activate=" + ActivateToggleKey + " nearest=" + FreeformTalkKey + " voice=" + VoiceRecordKey)
        EndIf

        ; One-line health summary from the plugin ("UNITY ready", or what's
        ; missing: watcher not running, server unreachable, wrong game
        ; version). Shown once whenever it changes, and once after each load.
        String statusMessage = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "status", "message")
        If statusMessage != "" && statusMessage != LastStatusMessage
            LastStatusMessage = statusMessage
            Debug.Notification(statusMessage)
        EndIf

        ; Flushes text queued by ResolveAndSendPlayerInput when it had to
        ; start a fresh conversation before it could send anything (no
        ; conversation was active yet). Waits for WaitingForInput
        ; specifically, not ConversationActive - ConversationActive flips
        ; synchronously inside StartConversationWithActor, before C++'s
        ; BridgeMonitorThread has necessarily even seen the "start"
        ; request yet, so it's not real confirmation of anything. This
        ; runs every 0.5s already (this whole timer chain), so no new
        ; polling loop is needed.
        If PendingAutoSendInput != "" && WaitingForInput
            String toSend = PendingAutoSendInput
            PendingAutoSendInput = ""
            Nonce += 1
            CassiopeiaPapyrusExtender.WriteIni(BridgePath, BridgeIni, "request", "player_input", toSend)
            CassiopeiaPapyrusExtender.WriteIni(BridgePath, BridgeIni, "request", "type", "player_input")
            CassiopeiaPapyrusExtender.WriteIni(BridgePath, BridgeIni, "request", "nonce", Nonce as String)
            WaitingForInput = False
            Debug.Notification("Mantella: Sent!")
        EndIf

        ; Poll for toggle_activate results here, NOT in aiTimerID==1 - that
        ; timer chain only runs while ConversationActive is true, but
        ; toggle_activate is only ever requested while ConversationActive is
        ; FALSE. This heartbeat (aiTimerID==3) runs unconditionally every
        ; 0.5s from OnInit onward, so it's the only timer guaranteed to be
        ; alive during the window a toggle result needs to be picked up.
        String activationStatus = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "activation", "status")
        String activationName = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "activation", "name")
        String activationCombined = activationStatus + "|" + activationName
        If activationStatus != "" && activationCombined != LastActivationStatus
            If activationStatus == "active"
                Debug.Notification("Mantella: " + activationName + " is now AI-activated")
            ElseIf activationStatus == "inactive"
                Debug.Notification("Mantella: " + activationName + " deactivated")
            ElseIf activationStatus == "rejected"
                Debug.Notification("Mantella: Cannot activate - " + activationName)
            EndIf
            LastActivationStatus = activationCombined
        EndIf

        ; Poll for bored-event starts, same reasoning as the toggle_activate
        ; block above: bored events fire autonomously from the C++ side
        ; (main.cpp's MaybeTriggerBoredEvent) precisely when ConversationActive
        ; is false, so this needs a timer chain that's alive regardless of
        ; conversation state - this heartbeat is that chain. Guarded on
        ; !ConversationActive/!BoredEventActive as belt-and-suspenders: the
        ; C++ side already gates bored-event firing on !g_conversationActive,
        ; but checking here too costs nothing and avoids ever double-starting
        ; aiTimerID==4.
        String boredType = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "bored", "type")
        String boredNonce = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "bored", "nonce")
        If boredType == "bored_start" && boredNonce != LastBoredNonce
            ; Fires regardless of the guard conditions below, deliberately -
            ; this is the "did Papyrus even see it" check. If this never
            ; shows up on screen, the [bored] section isn't being read at
            ; all (or the nonce/type values aren't what's expected). If it
            ; shows up but nothing further happens, the guard conditions
            ; (BoredEventActive/ConversationActive) are the blocker.
            Debug.Trace("Mantella: bored_start seen (active=" + BoredEventActive as String + " conv=" + ConversationActive as String + ")")
        EndIf
        If boredType == "bored_start" && boredNonce != LastBoredNonce && !BoredEventActive && !ConversationActive
            LastBoredNonce = boredNonce
            String boredSpeakerName = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "bored", "speaker")
            String boredFormIdStr = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "bored", "speaker_formid")
            Actor boredStartActor = None

            ; PRIMARY: resolve by FormID, not name. Confirmed via in-game
            ; diagnostic testing that GetFormsByTESFullName(boredSpeakerName)
            ; returns 0 forms here - the name was captured on the C++ side
            ; via GetDisplayFullName(), which evidently doesn't always match
            ; what GetFormsByTESFullName searches against, unlike the normal
            ; per-line resolution elsewhere in this script (aiTimerID==1),
            ; whose name originates from this script's own GetReferenceName()
            ; instead and round-trips correctly by construction. FormID
            ; sidesteps string matching entirely - C++ already has the
            ; number, no lookup needed.
            If boredFormIdStr != ""
                Int boredFormId = boredFormIdStr as Int
                Form boredForm = Game.GetForm(boredFormId)
                boredStartActor = boredForm as Actor
                If boredStartActor == None
                    Debug.Trace("Mantella: bored FormID 0x" + boredFormId + " did not resolve to an Actor")
                EndIf
            EndIf

            ; FALLBACK: name-based lookup, same as before, only tried if
            ; FormID resolution didn't work (missing field, or GetForm
            ; came back empty/non-Actor for some reason).
            If boredStartActor == None
                Form[] boredStartCandidates = CassiopeiaPapyrusExtender.GetFormsByTESFullName(boredSpeakerName)
                Int boredStartIndex = 0
                While boredStartIndex < boredStartCandidates.Length && boredStartActor == None
                    Actor boredStartCandidate = boredStartCandidates[boredStartIndex] as Actor
                    If boredStartCandidate != None
                        boredStartActor = boredStartCandidate
                    EndIf
                    boredStartIndex += 1
                EndWhile
            EndIf

            If boredStartActor != None
                BoredEventSpeakerActor = boredStartActor
                LastSayActor = None ; fresh exchange - don't face someone from an older one
                BoredEventActive = True
                Debug.Trace("Mantella: bored event started for " + boredSpeakerName)
                StartTimer(0.5, 4)
            Else
                Debug.Trace("Mantella: bored FAILED - '" + boredSpeakerName + "' unresolved (FormID and name both failed)")
            EndIf
        EndIf

        ; Voice transcription ready - C++'s VoiceRecordThread finished
        ; capturing and uploading, and is handing back the transcribed
        ; text. Routes through the SAME ResolveAndSendPlayerInput shared
        ; handler the G-key submit path uses, instead of the old bespoke
        ; gate that required ConversationActive already true and silently
        ; discarded the transcription otherwise. Still guarded on
        ; !IsAccumulating - if the player is mid-typing a separate text
        ; message when a voice transcription comes back, don't stomp on
        ; that in-progress input.
        String voiceMsgType = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "voice", "type")
        String voiceMsgNonce = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "voice", "nonce")
        If voiceMsgType == "transcription_ready" && voiceMsgNonce != LastVoiceTranscriptionNonce
            ; Fires regardless of the state gate below, deliberately - same
            ; "did Papyrus even see it" diagnostic pattern that resolved the
            ; bored-event trigger mystery earlier tonight. If this never
            ; shows on screen, Papyrus isn't reading [voice] correctly (or
            ; the [voice] type/nonce keys are getting clobbered by the
            ; shared start/stop-recording writes into the same section -
            ; see the comment on this shared-section design a few lines
            ; up). If it shows but nothing further happens, IsAccumulating
            ; tells us whether that guard is what's blocking it.
            Debug.Trace("Mantella: voice transcription seen (active=" + ConversationActive as String + " waiting=" + WaitingForInput as String + " accumulating=" + IsAccumulating as String + ")")
            LastVoiceTranscriptionNonce = voiceMsgNonce
            String voiceText = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "voice", "text")
            If voiceText != "" && !IsAccumulating
                ResolveAndSendPlayerInput(self, voiceText)
            ElseIf voiceText != ""
                Debug.Notification("Mantella: Currently accumulating text input - finish or send that first")
            EndIf
        EndIf

        StartTimer(0.5, 3)
    ElseIf aiTimerID == 4
        ; Bored-event speaking-poll loop. Mirrors aiTimerID==1's scene-
        ; triggering logic (same [speaking] section, same ForceRefTo/
        ; ForceStart pattern, same per-line speaker_name resolution), but
        ; gated on BoredEventActive/BoredEventSpeakerActor instead of
        ; ConversationActive/CurrentSpeakerActor, and checks for a
        ; bored_end signal (written by C++'s PlayBoredEventQueue once
        ; turn_done is reached and the queue is drained) before doing
        ; anything else, since that's this timer's exit condition -
        ; unlike aiTimerID==1, which exits via ConversationActive going
        ; false from the G/Escape key handler, aiTimerID==4 has no player
        ; keypress to end on and must poll for completion instead.
        String boredEndType = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "bored", "type")
        If boredEndType == "bored_end"
            ClearHeads()
            If MantellaScene != None
                MantellaScene.Stop()
            EndIf
            If MantellaScene2 != None
                MantellaScene2.Stop()
            EndIf
            AliasedActor1 = None
            AliasedActor2 = None
            LastUsedSceneNum = 1
            BoredEventActive = False
            BoredEventSpeakerActor = None
            LastSayActor = None
            CassiopeiaPapyrusExtender.WriteIni(BridgePath, BridgeIni, "bored", "type", "idle")
            Debug.Trace("Mantella: bored event ended")
            Return ; do not re-arm - this bored event is over
        EndIf

        If !BoredEventActive
            Return ; safety net - should not happen, but avoid a runaway re-arm loop
        EndIf

        String boredSpeakingActive = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "speaking", "active")
        String boredWemReady = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "speaking", "wem_ready")
        If boredSpeakingActive == "1" && boredWemReady == "1" && BoredEventSpeakerActor != None
            String boredDurationStr = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "speaking", "duration")
            Float boredDuration = boredDurationStr as Float
            If boredDuration <= 0.0
                boredDuration = 2.0
            EndIf

            Actor boredLineSpeaker = BoredEventSpeakerActor
            ; PRIMARY: resolve by FormID, matching timer 1's already-
            ; fixed pattern. C++'s PlayQueuedLine writes speaker_formid
            ; for every line it plays regardless of which timer ends up
            ; consuming it - this block previously only ever did the
            ; name-based fallback below, a gap that went unnoticed while
            ; bored events were always single-speaker monologues, but
            ; matters now that bored-originated exchanges can carry
            ; rechat continuations with a second speaker through this
            ; exact timer.
            String boredLineFormIdStr = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "speaking", "speaker_formid")
            Bool boredLineResolved = False
            If boredLineFormIdStr != "" && boredLineFormIdStr != "0"
                Int boredLineFormId = boredLineFormIdStr as Int
                Actor boredLineByFormId = Game.GetForm(boredLineFormId) as Actor
                If boredLineByFormId != None
                    boredLineSpeaker = boredLineByFormId
                    boredLineResolved = True
                EndIf
            EndIf

            ; FALLBACK: name-based lookup, only tried if FormID resolution
            ; didn't work. Unchanged from the original implementation.
            String boredLineSpeakerName = CassiopeiaPapyrusExtender.ReadIni(BridgePath, BridgeIni, "speaking", "speaker_name")
            If !boredLineResolved && boredLineSpeakerName != ""
                Form[] boredLineCandidates = CassiopeiaPapyrusExtender.GetFormsByTESFullName(boredLineSpeakerName)
                Bool boredFoundMatch = False
                Int boredCandidateIndex = 0
                While boredCandidateIndex < boredLineCandidates.Length && !boredFoundMatch
                    Actor boredCandidateActor = boredLineCandidates[boredCandidateIndex] as Actor
                    If boredCandidateActor != None
                        boredLineSpeaker = boredCandidateActor
                        boredFoundMatch = True
                    EndIf
                    boredCandidateIndex += 1
                EndWhile
                If !boredFoundMatch
                    Debug.Trace("Mantella: bored speaker_name '" + boredLineSpeakerName + "' did not resolve to an Actor (" + boredLineCandidates.Length + " candidate form(s) checked) - falling back to BoredEventSpeakerActor")
                EndIf
            EndIf

            If UseSayDelivery && MantellaSayTopic != None
                DeliverLineWithSay(boredLineSpeaker, GetFacingTarget(boredLineSpeaker))
            Else
            Actor boredFacing = GetFacingTarget(boredLineSpeaker)
            CassiopeiaPapyrusExtender.RotateActor(boredLineSpeaker, boredLineSpeaker.GetAngleZ() + boredLineSpeaker.GetHeadingAngle(boredFacing), 0.0)

            ; Same scene-selection logic as timer 1 - shared AliasedActor1/
            ; AliasedActor2 state, so a speaker already assigned a slot by
            ; a G-key conversation (or vice versa) keeps that same slot
            ; here too. Same "Player" exclusion as timer 1 too - see that
            ; block's comment for the full reasoning.
            Int boredTargetSceneNum = 0
            If boredLineSpeakerName == "Player"
                boredTargetSceneNum = LastUsedSceneNum
            Else
                boredTargetSceneNum = SelectSpeakerScene(boredLineSpeaker)
                LastUsedSceneNum = boredTargetSceneNum
            EndIf
            Scene boredTargetScene = None
            If boredTargetSceneNum == 1
                boredTargetScene = MantellaScene
            ElseIf boredTargetSceneNum == 2
                boredTargetScene = MantellaScene2
            EndIf

            ; ONLY stop the TARGET scene, not the other one - same
            ; experiment as timer 1's version, see that block's comment
            ; for the full reasoning and the known risk.
            If boredTargetScene != None
                boredTargetScene.Stop()
                Utility.Wait(0.15)
            EndIf

            If boredTargetScene != None && boredLineSpeaker != None
                boredTargetScene.ForceStart()
                AimHeads(boredLineSpeaker, boredFacing)
                LastSayActor = boredLineSpeaker
                Debug.Trace("Mantella: bored scene started: " + boredLineSpeakerName + " scene=" + boredTargetSceneNum as String)
            Else
                Debug.Trace("Mantella: bored scene FAILED - scene or actor None")
            EndIf
            EndIf ; UseSayDelivery
            CassiopeiaPapyrusExtender.WriteIni(BridgePath, BridgeIni, "speaking", "active", "0")
            CassiopeiaPapyrusExtender.WriteIni(BridgePath, BridgeIni, "speaking", "wem_ready", "0")
            StartTimer(boredDuration, 2) ; reuses the existing generic "stop scene after voiceline" handler
        EndIf

        StartTimer(0.5, 4)
    EndIf
EndEvent

Function TextInputMenu_EndEditText(String sInputText) global
    Quest mantellaQuest = Game.GetFormFromFile(0x00000807, "MantellaStarfield.esp") as Quest
    If mantellaQuest == None
        Return
    EndIf
    User:MantellaDialogueQuestScript script = mantellaQuest as User:MantellaDialogueQuestScript
    If script == None
        Return
    EndIf

    ; Handle rename flow
    If script.IsRenaming
        script.IsRenaming = False
        If sInputText != "" && script.RenameTargetActor != None
            String refIDHex = CassiopeiaPapyrusExtender.GetHexFormID(script.RenameTargetActor as Form)
            CassiopeiaPapyrusExtender.WriteIni(script.NamesPath, script.NamesIni, "Names", refIDHex, sInputText)
            Debug.Notification("Mantella: Renamed to " + sInputText)
            Debug.Trace("Mantella: Saved rename " + refIDHex + " = " + sInputText)
        Else
            Debug.Notification("Mantella: Rename cancelled")
        EndIf
        script.RenameTargetActor = None
        Return
    EndIf

    ; Handle normal player input accumulation. ConversationActive
    ; requirement removed - IsAccumulating can now be true before a
    ; conversation exists (opened via the unified ActivationKey branch),
    ; and TextInputMenu_EndEditText just needs to know accumulation is in
    ; progress, not that a specific NPC is already engaged.
    If sInputText != "" && script.IsAccumulating
        If script.AccumulatedInput == ""
            script.AccumulatedInput = sInputText
        Else
            script.AccumulatedInput = script.AccumulatedInput + " " + sInputText
        EndIf
        Debug.Notification("Mantella: Press T for more, G to send")
        Debug.Trace("Mantella: Accumulated so far: " + script.AccumulatedInput)
    EndIf
EndFunction
