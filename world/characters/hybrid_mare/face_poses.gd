extends RefCounted
## The eyes keep the authored blink, pupil and lid controls. The ink, mouth and timing
## below give each of the 23 expressions a distinct silhouette and attack.
## Upper lids, cheeks, iris proportions, pupil dilation and white heart shines are separate.
## Mouth entries always drive the real native lip/teeth/tongue rig. An empty map retains
## the ordinary closed resting smile; explicit smile 0 requests a neutral mouth.
const EYE_POSES := {
	"confident": {"sculpt":{"lid_flat_L":1, "lid_flat_R":1, "lid_angry_L":0.68, "lid_angry_R":0.68, "cheek_raise_R":0.82}, "iris_shape":[0.98, 1.06], "iris_drop":0.06, "shine_drop":0.17, "pupil":1},
	"squeezed": {"sculpt":{"lid_flat_L":1, "lid_flat_R":1, "lid_low_L":.26, "lid_low_R":.33, "lid_angry_L":.06, "lid_angry_R":.09, "cheek_raise_L":.13, "cheek_raise_R":.17}, "iris_shape":[1,1], "iris_drop":.095, "shine_drop":.19, "pupil":.94},
	"crooked": {"sculpt":{"eye_wide_L":.36, "lid_flat_R":.37, "cheek_raise_R":.66}, "iris_shape":[1,1.04], "iris_drop":.015, "shine_drop":0, "pupil":1},
	"country": {"sculpt":{"lid_flat_L":.52, "lid_flat_R":.47, "lid_sad_L":.055, "lid_sad_R":.045, "cheek_raise_L":.16, "cheek_raise_R":.13}, "iris_shape":[1,1.04], "iris_drop":.032, "shine_drop":.05, "pupil":1},
	"suspicious": {"sculpt":{"lid_flat_L":.9, "lid_flat_R":1, "lid_low_L":.15, "lid_low_R":.46, "lid_angry_L":.18, "lid_angry_R":.42, "cheek_raise_L":.3, "cheek_raise_R":.56}, "iris_shape":[.91,1.02], "iris_drop":.1, "shine_drop":.19, "pupil":.89},
	"teasing": {"sculpt":{"eye_smile_L":.125, "lid_flat_L":.16, "cheek_raise_L":.48, "eye_wide_R":.28, "cheek_raise_R":.11}, "iris_shape":[1.01,1.06], "iris_drop":.016, "shine_drop":.02, "pupil":1.13},
	"wry": {"sculpt":{"lid_flat_R":.22, "eye_smile_L":.16, "cheek_raise_L":.61, "cheek_raise_R":.49}, "iris_shape":[1.03,1], "iris_drop":.016, "shine_drop":.035, "pupil":1.06},
	"laugh": {"sculpt":{"eye_smile_L":1, "eye_smile_R":.17, "cheek_raise_L":.32, "cheek_raise_R":.51}, "iris_shape":[1.04,1.03], "iris_drop":.012, "shine_drop":0, "pupil":1.1},
	"wince": {"sculpt":{"eye_smile_L":1, "eye_smile_R":1, "lid_angry_L":.21, "lid_angry_R":.31, "cheek_raise_L":.49, "cheek_raise_R":.57}, "iris_shape":[1,1], "iris_drop":0, "shine_drop":0, "pupil":.85},
	"warm": {"sculpt":{"cheek_raise_L":0.22, "cheek_raise_R":0.22}, "iris_shape":[1.06, 1.04], "iris_drop":0.015, "shine_drop":0, "pupil":1.12},
	"delighted": {"sculpt":{"eye_smile_L":1, "eye_smile_R":1}, "iris_shape":[1.04, 1.04], "iris_drop":0, "shine_drop":0, "pupil":1.15},
	"sad": {"sculpt":{"lid_flat_L":.83, "lid_flat_R":.88, "lid_sad_L":1, "lid_sad_R":.98, "cheek_raise_L":.29, "cheek_raise_R":.37}, "iris_shape":[1,1.07], "iris_drop":.084, "shine_drop":.065, "pupil":1.12},
	"rage": {"sculpt":{"lid_flat_L":1, "lid_flat_R":1, "lid_low_L":0.25, "lid_low_R":0.25, "lid_angry_L":1, "lid_angry_R":1, "cheek_raise_L":0.75, "cheek_raise_R":0.75}, "iris_shape":[0.9, 0.95], "iris_drop":0.12, "shine_drop":0.2, "pupil":0.3},
	"angry": {"sculpt":{"lid_flat_L":1, "lid_flat_R":1, "lid_angry_L":0.95, "lid_angry_R":0.95, "cheek_raise_L":0.68, "cheek_raise_R":0.68}, "iris_shape":[0.95, 1.03], "iris_drop":0.09, "shine_drop":0.16, "pupil":0.82},
	"fear": {"sculpt":{"eye_wide_L":0.75, "eye_wide_R":0.75}, "iris_shape":[0.78, 0.78], "iris_drop":0.025, "shine_drop":0, "pupil":0.6},
	# Happy faces widen the iris and dilate the pupil (dev 2026-11-22: "the eyes and pupils should
	# dilate when she's happy"): happy, glad, warm, delighted, affectionate and gasp.
	# Gasp ":D" (dev 2026-11-22): open upper lids, and the cheeks push the lower lids up a little in a
	# straight line, as on Hope's model ("you know how cheeks push up the bottom eyelid").
	"gasp": {"sculpt":{"eye_wide_L":0.45, "eye_wide_R":0.45, "cheek_raise_L":0.55, "cheek_raise_R":0.55}, "iris_shape":[1.04, 1.06], "iris_drop":0, "shine_drop":0, "pupil":1.1},
	"wide": {"sculpt":{"eye_wide_L":0.6, "eye_wide_R":0.6}, "iris_shape":[0.87, 0.92], "iris_drop":0, "shine_drop":0, "pupil":0.7},
	"anticipation": {"sculpt":{"eye_wide_L":.79, "eye_wide_R":.72, "cheek_raise_L":.41, "cheek_raise_R":.45}, "iris_shape":[.89,.88], "iris_drop":0, "shine_drop":0, "pupil":.83},
	"affectionate": {"sculpt":{"cheek_raise_L":.37, "cheek_raise_R":.29, "lid_sad_L":.17, "lid_sad_R":.13, "eye_wide_L":.17, "eye_wide_R":.15}, "iris_shape":[1.03,1.04], "iris_drop":.012, "shine_drop":0, "pupil":1.09},
	"disgust": {"sculpt":{"eye_wide_L":.45, "lid_flat_R":.83, "lid_angry_R":.6, "cheek_raise_L":.25, "cheek_raise_R":.71}, "iris_shape":[.9,.99], "iris_drop":.025, "shine_drop":.03, "pupil":.84},
	"confused": {"sculpt":{"lid_flat_L":.76, "lid_sad_L":.33, "eye_wide_R":.58, "cheek_raise_L":.32}, "iris_shape":[.96,.98], "iris_drop":.012, "shine_drop":.04, "pupil":.93},
	"shy": {"sculpt":{"lid_flat_L":.21, "lid_flat_R":.27, "lid_sad_L":.52, "lid_sad_R":.63, "cheek_raise_L":.35, "cheek_raise_R":.31}, "iris_shape":[1.03,1.04], "iris_drop":.066, "shine_drop":.07, "pupil":1.08},
	# Smiling eyes for the faces that must read apart from the resting closed smile (dev 2026-11-03:
	# "neutral, happy, delighted and amused faces all look the same").
	# Delighted settles here after its brief closed-eye laugh (dev 2026-11-03: the earlier
	# 0.3/0.55 smiling eyes "a little less strong").
	"glad": {"sculpt":{"eye_smile_L":0.22, "eye_smile_R":0.22, "cheek_raise_L":0.42, "cheek_raise_R":0.42}, "iris_shape":[1.07, 1.05], "iris_drop":0.02, "shine_drop":0, "pupil":1.15},
	"happy": {"sculpt":{"eye_smile_L":0.1, "eye_smile_R":0.1, "cheek_raise_L":0.25, "cheek_raise_R":0.25}, "iris_shape":[1.07, 1.05], "iris_drop":0.02, "shine_drop":0, "pupil":1.15},
	"ooo": {"sculpt":{"eye_wide_L":0.35, "eye_wide_R":0.35}, "iris_shape":[0.64, 0.7], "iris_drop":0.02, "shine_drop":0, "pupil":0.7},
}
const MOUTH_POSES := {
	"frown": {"frown_big":0.9},
	"neutral": {"smile":0},
	"closed_smile": {"smile":1},
	# The resting face is already the full closed smile, so happy faces widen it.
	"grin": {"smile":1, "smile_big":0.45},
	"big_grin": {"smile":1, "smile_big":0.85},
	"amused": {"smile":1, "smirk":0.5},
	"smirk": {"smirk":1},
	"teeth": {"yikes":1},
	"pain": {"yikes":0.75, "frown_big":0.25},
	"ooo": {"round":1.0},
	"side_grin": {"smile":0.78, "smirk":0.48, "smile_big":0.48},
}
const LINE_FACES := {
	"neutral": {"mouth":{}, "lids":0},
	"happy": {"mouth":MOUTH_POSES.grin, "eye_pose":EYE_POSES.happy, "brows":"brows_wide", "weight":.25, "ears":"ears_alert", "ear_weight":.54},
	"delighted": {"mouth":MOUTH_POSES.big_grin, "eye_pose":EYE_POSES.delighted, "eye_settle":EYE_POSES.glad, "brows":"brows_wide", "weight":.43, "ears":"ears_alert", "ear_weight":.84},
	"silly": {"mouth":MOUTH_POSES.side_grin, "eye_pose":EYE_POSES.laugh, "eye_settle":EYE_POSES.teasing, "accent":.48, "brows":"brows_confused_left", "weight":.72, "ears":"ears_alert", "ear_weight":.48},
	"amused": {"mouth":MOUTH_POSES.amused, "eye_pose":EYE_POSES.wry, "brows":"brows_happy_right", "weight":.39, "ears":"ears_side", "ear_weight":.21},
	"crookedsmile": {"mouth":MOUTH_POSES.smirk, "eye_pose":EYE_POSES.crooked, "brows":"brows_happy_right", "weight":.8, "ears":"ears_alert", "ear_weight":.32},
	"relaxed": {"mouth":{"smile":.62}, "eye_pose":EYE_POSES.country, "ears":"ears_side", "ear_weight":.38},
	"shy": {"mouth":{"smile":.32}, "eye_pose":EYE_POSES.shy, "blush":.45, "brows":"brows_sad", "weight":.39, "ears":"ears_side", "ear_weight":.58},
	"sad": {"mouth":MOUTH_POSES.frown, "eye_pose":EYE_POSES.sad, "brows":"brows_sad", "weight":.92, "ears":"ears_side", "ear_weight":.84},
	"annoyed": {"mouth":{"frown_big":.69}, "eye_pose":EYE_POSES.squeezed, "brows":"brows_angry", "weight":.45, "ears":"ears_side", "ear_weight":.41},
	"angersmug": {"mouth":MOUTH_POSES.smirk, "eye_pose":EYE_POSES.confident, "brows":"brows_happy_right", "weight":.66, "ears":"ears_alert", "ear_weight":.28},
	"suspicious": {"mouth":MOUTH_POSES.neutral, "eye_pose":EYE_POSES.suspicious, "brows":"brows_confused_left", "weight":.79, "ears":"ears_side", "ear_weight":.36},
	"angry": {"mouth":{"frown_big":1}, "eye_pose":EYE_POSES.angry, "brows":"brows_angry", "weight":.6, "ears":"ears_agitated", "ear_weight":.68, "brace":.75},
	"ponyrage": {"mouth":MOUTH_POSES.teeth, "eye_pose":EYE_POSES.rage, "brows":"brows_angry", "weight":.94, "ears":"ears_agitated", "ear_weight":.95, "brace":1.0},
	"fearful": {"mouth":{"yikes":.89}, "eye_pose":EYE_POSES.fear, "brows":"brows_sad", "weight":.78, "ears":"ears_side", "ear_weight":.91},
	"disgusted": {"mouth":{"yikes":.64, "frown_big":.26}, "eye_pose":EYE_POSES.disgust, "brows":"brows_confused_left", "weight":.74, "ears":"ears_side", "ear_weight":.75},
	"gasp": {"mouth":{"gasp":1.0, "smile":.47}, "eye_pose":EYE_POSES.gasp, "brows":"brows_wide", "weight":.8, "ears":"ears_alert", "ear_weight":1},
	"surprised": {"mouth":{"open_soft":.25}, "eye_pose":EYE_POSES.wide, "brows":"brows_wide", "weight":.89, "ears":"ears_alert", "ear_weight":.92},
	"confused": {"mouth":{"frown_big":.35}, "eye_pose":EYE_POSES.confused, "brows":"brows_confused_left", "weight":.7, "ears":"ears_alert", "ear_weight":.38},
	"ooo": {"mouth":MOUTH_POSES.ooo, "eye_pose":EYE_POSES.ooo, "brows":"brows_wide", "weight":.49, "ears":"ears_alert", "ear_weight":.71},
	"anticipation": {"mouth":MOUTH_POSES.closed_smile, "eye_pose":EYE_POSES.anticipation, "brows":"brows_wide", "weight":.54, "ears":"ears_alert", "ear_weight":.96},
	"affectionate": {"mouth":{"smile":.92}, "eye_pose":EYE_POSES.affectionate, "brows":"brows_sad", "weight":.29, "ears":"ears_alert", "ear_weight":.27},
	"pain": {"mouth":MOUTH_POSES.pain, "eye_pose":EYE_POSES.wince, "brows":"brows_sad", "weight":1, "ears":"ears_agitated", "ear_weight":.81},
}

## Maud speaks with her ordinary visemes. Her resting expression persists
## through a greeting. Exceptional moments have small, deliberate changes.
const RESTRAINED := {
	"delighted":{"mouth":{"smile":.33},"ears":"ears_alert","ear_weight":.27},
	"amused":{"mouth":{"smile":.18},"ears":"ears_alert","ear_weight":.18},
	"affectionate":{"mouth":{"smile":.21},"ears":"ears_side","ear_weight":.14},
	"crookedsmile":{"mouth":{"smirk":.18}},
	"surprised":{"eye_pose":{"sculpt":{"eye_wide_L":.24,"eye_wide_R":.24},"pupil":.92},"ears":"ears_alert","ear_weight":.34},
	"gasp":{"eye_pose":{"sculpt":{"eye_wide_L":.32,"eye_wide_R":.32},"pupil":.86},"mouth":{"open_soft":.12}},
	"sad":{"eye_pose":{"sculpt":{"lid_sad_L":.31,"lid_sad_R":.31}},"mouth":{"frown":.2},"ears":"ears_side","ear_weight":.35},
	"annoyed":{"eye_pose":{"sculpt":{"lid_angry_L":.17,"lid_angry_R":.17}},"mouth":{"frown":.11}},
	"angry":{"eye_pose":{"sculpt":{"lid_angry_L":.43,"lid_angry_R":.43}},"mouth":{"frown":.26},"ears":"ears_agitated","ear_weight":.37},
	"ponyrage":{"eye_pose":{"sculpt":{"lid_angry_L":.63,"lid_angry_R":.63}},"mouth":{"frown":.45},"ears":"ears_agitated","ear_weight":.55},
	"fearful":{"eye_pose":{"sculpt":{"eye_wide_L":.25,"eye_wide_R":.25},"pupil":.71},"ears":"ears_side","ear_weight":.44},
	"confused":{"eye_pose":{"sculpt":{"eye_wide_L":.14,"lid_low_R":.17}}},
	"suspicious":{"eye_pose":{"sculpt":{"lid_low_L":.33,"lid_low_R":.19}}},
	"pain":{"eye_pose":EYE_POSES.wince,"mouth":{"frown":.41},"ears":"ears_agitated","ear_weight":.55},
}
