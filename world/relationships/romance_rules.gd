extends RefCounted
## Relationship overhaul (docs/THREAD_FIX_RELATIONSHIP_2026_11_19.md; dev 2026-11-15: "It shouldn't
## be hard-locked ... The llm SHOULD have agency"). What counts toward love from game facts, the
## tolerant readers for what she and Anon actually said, and the numbers of the casual/committed
## split. Pure data and functions; player_bonds.gd and relationship_runtime.gd apply them.

## Rollback switch. false brings back the 0.3.1 behaviour: love only from the model's [romance] tags,
## no reading of her words for a yes or a kiss invitation, no casual/committed tracking, dates counted
## only while the game itself steers her, and her yes held to the same gates as her own offers.
const FACTS := true

## Relationship overhaul 2026-11-21: how often a reader below was called. With bond_rules.gd DYNAMIC
## on, nothing calls them (tools/relationships/test_bond_old_readers.gd counts it).
static var reads := 0

## Love from what actually happened, in romance points before the relationship pace. Every gain still
## passes pony_impressions.gd: nothing before Friend, the per-sitting budget and the per-day limit.
## [amount, minimum real seconds between two of that kind for one pony].
const LOVE := {
	"romantic_talk": [1, 60.0],   # he was romantic and her reply was warm, but carried no romance tag
	"kiss": [1, 300.0],           # a kiss she returned
	"her_kiss": [2, 300.0],       # a kiss she chose herself
	"affection": [1, 600.0],      # a welcomed hug or a held hoof
	"gift": [1, 0.0],             # a gift or food she accepted (once a game day, GIFT_DAYS)
	"activity": [1, 0.0],         # a shared activity (walk, meal, fishing...); its own cooldowns apply
	"date": [2, 0.0],             # an agreed date kept
	"together": [1, 0.0],         # every TOGETHER_LOVE_S spent near each other
	"intimacy": [2, 0.0],         # committed intimacy an adult mod reports (casual adds none)
}
const GIFT_DAYS := 1.0
const TOGETHER_LOVE_S := 1200.0

## --- Two tracks: friendship and romance (Anon 2026-12-03) ---------------------------------------
## "make it harder for mares to get a crush because people are saying it's way too easy" and "there
## needs to be like, a difference between a relationship developing platonically and romantically".
## Friendly acts (talk, gifts, food, grooming, help, favours, walks, hugs between friends, time
## together) build friendship and trust; love XP grows from romantic signals. Every number of the
## romance track is here (pony_impressions.gd commit applies them; bond_ladder.gd LOVE_XP keeps the
## level thresholds). Setbacks (negative romance) are never touched by any of this.
##
## Where a love gain came from (pony_impressions.gd love_source): a LOVE key above, "grooming" (the
## Grooming mod's commit) or "tag" (her own [romance] tag: the model's judgement that the moment
## was romantic).
const ROMANTIC_SOURCES := ["tag", "romantic_talk", "kiss", "her_kiss", "date", "intimacy"]
## Friendly sources only spill over into love: at most SPILL_PER_DAY love a game day from all of
## them together, and before a crush never more than SPILL_BEFORE_CRUSH in all.
const FRIENDLY_SOURCES := ["gift", "activity", "together", "affection", "grooming"]
const SPILL_PER_DAY := 1
const SPILL_BEFORE_CRUSH := 6
## Once they are a couple (dating or further), touch is part of the romance and counts in full.
const COUPLE_ROMANTIC := ["affection", "grooming"]
## Diminishing returns: the n-th love gain from the same source on the same game day is worth
## REPEAT_DECAY^(n-1) of the first (1, 0.6, 0.36, ...). Fractions are carried to the next gain.
const REPEAT_DECAY := 0.6
## Her own [romance] judgement is not an act he can repeat: it is held only by the sitting and day
## limits (pony_impressions.gd), so a long romantic talk keeps showing on the meter.
const NO_DECAY := ["tag"]
## Love a game day (before a crush, then after one). Replaces pony_impressions.gd's 8 and 14.
const LOVE_PER_DAY := [5, 10]
## The crush bar. Love stops one point short of bond_ladder.gd LOVE_XP.crush until BOTH hold:
## - friendship XP of at least CRUSH_FRIEND_XP (60 = Good Friend, bond_ladder.gd FRIEND_XP[0]), and
## - romantic signals that counted on at least CRUSH_ROMANTIC_DAYS different game days.
## With LOVE_PER_DAY[0] and the decay, a crush takes about six game days of real romance.
const CRUSH_FRIEND_XP := 60
const CRUSH_ROMANTIC_DAYS := 3
## Love XP at which her prompt says she has begun to notice him (bond_rules.gd FIXED_LOVE_XP).
const NOTICING_XP := 10
## Her own offers follow the same bar (player_bonds.gd eligible): she asks him on a date once she
## notices him, asks him to be her partner only with a crush, and proposes only once in love
## (bond_ladder.gd LOVE_XP.partner). His asks are still hers to answer at any level.
const OFFER_LOVE := {"date": 10, "dating": 30, "engagement": 150}
## Old saves (migration): a pony who already had love XP before the tracks existed is credited with
## one past romantic day per this much love, up to CRUSH_ROMANTIC_DAYS - 1, so nobody near a crush
## starts the day count from zero. Nobody's level or love XP changes.
const SEED_DAY_PER_LOVE := 10

## Agreed plans (outings and dates): how long after the yes the plan stays open, how long together
## completes any plan whatever the activity, and how near counts as together.
const PLAN_SECONDS := 1800.0
const PLAN_TOGETHER_S := 240.0
const PLAN_NEAR_M := 8.0

## A warm moment: she tagged romance or kissed him within this many seconds, so a kiss is welcome.
const WARM_SECONDS := 600.0
## Her spoken kiss invitation: the window and number of kisses it covers.
const KISS_INVITE_SECONDS := 180.0
const KISS_INVITE_USES := 3
## "Just now" moments in her prompt: their age limit and how many.
const MOMENT_SECONDS := 600.0
const MOMENTS := 3
## Flings: casual intimacy with this many different mares within FLING_DAYS game days makes town talk.
const FLING_DAYS := 7.0
const FLING_TALK := 3

## Anon being romantic: compliments, confessions, asking her out, tenderness. Lower-case text.
const ROMANTIC := [
	"\\byou('re| are| look| looked| seem)( so| really| very| truly| absolutely| quite| just)? (beautiful|gorgeous|pretty|cute|lovely|adorable|stunning|radiant|charming|perfect|wonderful|amazing)\\b",
	"\\bi (really |truly )?(love|adore|fancy|missed|miss) you\\b|\\bi('ve| have) (got |had )?(a crush|feelings) (on|for) you\\b|\\b(falling|fallen|fell) for you\\b|\\bi really like you\\b",
	"\\byour (eyes|mane|smile|coat|voice|laugh|tail|face|lips) (is|are|look|looks)\\b",
	"\\b(sweetheart|darling|my dear|beautiful|gorgeous|be mine|my heart|kiss|on a date|date with me|go out with me|marry me|be my (mare|girl|colt|boy)friend|hold you|cuddle)\\b",
]
## Her reply turns him down or hedges (any of these, and her yes is not read as a yes).
const REFUSALS := [
	"\\bno\\b(?!,? doubt)(?! one)(?! other)(?! way!)",
	"\\bnot (ready|yet|now|sure|so sure|right now|like that|that way|today|tonight)\\b",
	"\\b(just|only) friends\\b",
	"\\b(can't|cannot|couldn't|won't|wouldn't|shouldn't) (be|do|say|go|date|accept|kiss|right now)\\b",
	"\\b(don't|do not) (think|want|feel|know)\\b(?! what to say)",
	"\\btoo (soon|fast|quick|early)\\b", "\\brather not\\b", "\\bneed (some |more )?time\\b",
	"\\blet's (wait|not|slow)\\b", "\\bslow down\\b", "\\bmaybe\\b", "\\bperhaps\\b", "\\bi'm (sorry|afraid)\\b", "\\bsorry\\b",
	"\\bhold on\\b", "\\bwhoa\\b", "\\bnot so fast\\b",
]
const YES := "\\b(yes|yeah|yep|yess+|of course|absolutely|definitely|certainly|gladly|i'd love (to|that)|i would love (to|that)|i'd like that|i would like that|i accept|you bet|i thought you'd never ask|nothing would make me happier|i'd be (happy|honored|honoured|delighted|glad) to|i'm yours|be yours|i'd be your|i'll be your|i will be your|i'd love to be your)\\b"
## Her invitation to kiss, in her own words.
const KISS_INVITE := "\\b(kiss me|give me a kiss|gimme a kiss|how about a kiss|may i kiss you|can i kiss you|could i kiss you|let me kiss you|i (want|wanna|need) to kiss you|i'd (like|love) to kiss you|(want|wanna) (to )?kiss me|pucker up|plant one on me|smooch me|kiss me again|another kiss|one more kiss|kiss you|i (did |do |really )?want(ed)? (that|the|your|a) kiss)\\b"
const KISS_NOT := "\\b(don't|do not|won't|will not|never|not|no|stop|without) (\\w+ ){0,2}(kiss|smooch)"
## She asks him out herself in words (a question to him).
const HER_ASK := "\\b(be my (coltfriend|boyfriend|stallionfriend|marefriend|girlfriend|special somepony|very special somepony)|go out with me|go steady with me|start dating|be (a couple|together) with me|be mine)\\b"

static func _any(text: String, patterns: Array) -> bool:
	for pattern: String in patterns:
		if RegEx.create_from_string(pattern).search(text) != null: return true
	return false

static func lower(text: String) -> String:
	return text.to_lower().replace("’", "'").replace("‘", "'")

## Anon said something romantic to her.
static func romantic(said: String) -> bool:
	reads += 1
	return not said.strip_edges().is_empty() and _any(lower(said), ROMANTIC)

## Her words read as a clear yes: a yes and no refusal or hedge anywhere in the line.
static func says_yes(speech: String) -> bool:
	reads += 1
	var line := lower(speech)
	if refuses(line) or line.contains("?") or line.contains('"') or line.contains("“") or line.contains("”"):return false
	# Fallback only for a direct assent, never "the answer to that
	# other thing was yes" or an agreement with a condition.
	return RegEx.create_from_string("^(oh[,! ]+|well[,! ]+|why[,! ]+)?"+YES+"(?=[,.! ]|$)").search(line.strip_edges())!=null and not _any(line,["\\b(if|unless|but|except|however|provided|hypothetically|instead)\\b"])


static func refuses(speech:String)->bool:
	return _any(lower(speech),REFUSALS)

## She invites a kiss in her own words, and does not negate it.
static func invites_kiss(speech: String) -> bool:
	reads += 1
	var line := lower(speech)
	return RegEx.create_from_string(KISS_INVITE).search(line) != null and RegEx.create_from_string(KISS_NOT).search(line) == null

## She asks him out herself: a question to him naming the step, not negated.
static func asks_out(speech: String) -> bool:
	reads += 1
	var line := lower(speech)
	if not line.contains("?") or _any(line, REFUSALS): return false
	if _any(line,["\\b(would you like to|do you want to|shall we|could we|can we) (try dating|be a couple)\\b"]):return true
	for sentence: String in line.split("?", false):
		if RegEx.create_from_string(HER_ASK).search(sentence) != null and RegEx.create_from_string("\\b(don't|do not|won't|never|not)\\b").search(sentence) == null: return true
	return false

## Anon asks her out in words the strict request parser (relationship_intent.gd) does not take as
## the whole line, such as "I adore you. Want to make it official?" or "be my marefriend, please".
## Only ever used together with her plain yes in the same turn (relationship_runtime.gd _read_reply).
const HIS_ASK := "\\b(be my (marefriend|girlfriend|coltfriend|boyfriend|special somepony|very special somepony)|go out with me|go steady with me|start dating|date me|be (a couple|mine)|make (it|us|this|things) official|be official)\\b"
static func he_asks_out(said: String) -> bool:
	reads += 1
	return _his_sentence(said, HIS_ASK)

## Thread #11 1413 ("characters agree to move to a higher tier, but the tier never updates"): a
## proposal in his own words ("Purple Smart, will you marry me? I love you") is not the strict parser's
## whole line, and a model that forgets [agreed: engagement] left them dating. Read like he_asks_out,
## only while they are dating, and only beside her plain yes.
const HIS_PROPOSAL := "\\b(marry me|be my (wife|husband|bride|fiancee|fiance)|(will|would|could) you (please )?marry|(want|wanna) to marry you|get engaged|be engaged)\\b"
static func he_proposes(said: String) -> bool:
	reads += 1
	return _his_sentence(said, HIS_PROPOSAL)

static func _his_sentence(said: String, pattern: String) -> bool:
	# One complete question, with an optional direct address and a
	# trailing expression of affection. A later caveat invalidates it.
	var line:=lower(said.strip_edges())
	if line.count("?")!=1:return false
	var tail:=line.get_slice("?",1).strip_edges()
	if not tail.is_empty() and (not _any(tail,ROMANTIC) or _any(tail,REFUSALS) or RegEx.create_from_string("\\b(but|unless|except|however|instead|if)\\b").search(tail)!=null):return false
	var sentences:=RegEx.create_from_string("[.!\\n]+").sub(line.get_slice("?",0), "|", true).split("|",false)
	if sentences.is_empty():return false
	var direct:="^([a-z]+( [a-z]+)?, )?((do you |would you |will you |can we |should we |shall we |can you |could you )?(want to |like to |please )?)"
	return RegEx.create_from_string(direct+pattern+"(,? please)?$").search(sentences[-1].strip_edges())!=null


## Kept for old readers. Expressions never grant permission for contact.
const WARM_FACES := []

## An outing or date invitation in her words (for a generated offer she voiced without its tag).
static func invites(speech: String) -> bool:
	reads += 1
	var line := lower(speech)
	if _any(line, REFUSALS): return false
	return RegEx.create_from_string("\\b(would you like|do you want|want to|wanna|care to|how about|shall we|let's|will you|join me|come with me|with me\\?)\\b").search(line) != null

## The step an [agreed: ...] tag names, from the ways models write it; "" when it names none.
## "marry" is engagement here; player_bonds.agree() turns it into marriage once engaged.
const AGREED := {
	"dating": ["dating", "couple", "relationship", "together", "going_steady", "go_steady", "girlfriend", "boyfriend", "marefriend",
		"coltfriend", "stallionfriend", "partner", "partners", "romance", "lovers", "sweethearts", "new_couple", "going_out", "go_out",
		"be_my_marefriend", "be_your_marefriend", "be_my_coltfriend", "be_your_coltfriend", "be_your_girlfriend", "be_your_boyfriend",
		"special_somepony", "start_dating", "date_each_other", "official"],
	"date": ["date", "a_date", "date_night", "romantic_date", "dinner_date", "go_on_a_date"],
	"outing": ["outing", "picnic", "hangout", "hang_out", "walk", "stroll", "trip"],
	"move_in": ["move_in", "moving_in", "live_together", "living_together", "move_in_together", "cohabit", "share_a_home", "share_home"],
	"engagement": ["engagement", "engaged", "proposal", "propose", "marry", "marry_me", "fiance", "fiancee"],
	"marriage": ["marriage", "married", "wedding", "get_married", "wed"],
	"kiss": ["kiss", "a_kiss", "kisses", "smooch"],
	"hug": ["hug", "a_hug", "hugs", "embrace"],
}
static func agreed_kind(raw: String) -> String:
	var key := lower(raw).strip_edges().replace(" ", "_").replace("-", "_").trim_prefix("to_")
	for kind: String in AGREED:
		if key in AGREED[kind]: return kind
	return ""

## [relationship_answer: yes] or [relationship_answer: dating, yes]: the words models use for a yes or no.
const ANSWER_YES := ["yes", "true", "accept", "accepted", "y", "ok", "okay", "sure", "agree", "agreed", "yeah", "of_course", "gladly"]
const ANSWER_NO := ["no", "false", "decline", "declined", "refuse", "reject", "n", "nope", "not_now"]
