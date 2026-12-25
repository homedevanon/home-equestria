extends RefCounted
const TAP := {
	"lamp":"Porch light","pendant":"Room light","window":"Window","shutter":"Shutter","drape":"Curtain",
	"stair_drawer":"Open the drawer","door":"Open","wardrobe":"Change clothes","fridge":"Check the icebox",
	"piano":"Play piano","harp":"Pluck the harp","sink":"Run the tap","basin":"Wash up","lens_sink":"Rinse a lens",
	"shower":"Start shower","wc":"Flush","bath":"Draw a bath and soak","towel":"Dry off","hearth":"Light the fire",
	"hob":"Cook","recipe_book":"Browse recipes","baking":"Bake","pantry":"Check ingredients","sample":"Check recipes",
	"rain_chain":"Ring the rain cups","cistern":"Run the fountain","pottery":"Throw a pot","glaze":"Paint a pot",
	"pot_shelf":"Display a vase","herb":"Gather herbs","trellis":"Tend the vine","fruit":"Pick fruit",
	"picture":"Change the print","plant":"Water","bookcase":"Read","book_bins":"Read","rug":"Change rug colour",
	"counter":"Open a drawer","vent":"Ventilate","tea":"Pour tea","journal":"Read journal","night_chart":"Read star chart",
	"sketch":"Open the drawing book","notes":"Read notes","letters":"Get writing paper","clock":"Check the time",
	"seed":"Sort seeds","puzzle":"Turn a tile","puzzlebook":"Read puzzle clue","telescope":"Look through telescope",
	"orrery":"Set the planets moving","music":"Play a passage","score":"Hear the score","loom":"Pass the shuttle",
	"cut":"Arrange samples","patterns":"Turn pattern page","dye":"Choose dye","barrel":"Stir","pigment":"Mix pigment",
	"wash_brush":"Rinse brush","linen_press":"Fold linen","blanket_chest":"Inspect blankets","lamp_table":"Switch lamp",
	"prism":"Turn the prism","ground_lens":"Polish the lens","optical":"Align the prism","table":"Lay the table","round":"Set out tea",
}
const RELEASE := {
	"window":"Close window","door":"Close","shutter":"Unfold shutter","drape":"Tie back curtain","stair_drawer":"Close drawer",
	"fridge":"Close icebox","sink":"Turn off tap","basin":"Turn off tap","lens_sink":"Turn off tap","shower":"Stop shower",
	"bath":"Get out and drain","hearth":"Put out the fire","cistern":"Stop fountain","vent":"Close vent",
	"counter":"Close drawer","orrery":"Stop the planets","telescope":"Step back","tea":"Put cups away",
	"book_bins":"Browse the books","blanket_chest":"Put the blankets back","linen_press":"Stack the sheets","cut":"Stack the swatches","pot_shelf":"Take the vase","table":"Clear the table","round":"Clear the table","loom":"Return shuttle","lamp_table":"Switch off",
}
static func text(rule:Dictionary,on:bool) -> String:
	var key:String=rule.action
	if rule.has("lesson"):return "Listen to the phrase"
	if key=="directory":return "Find a place on the map"
	if key=="post_slot":return "How to post a letter"
	if key=="exhibit":return "Turn the exhibit"
	if key=="lamp_table":return "Switch off the lamp" if on else "Switch on the lamp"
	if key=="pendant":return ("Turn off " if on else "Light ")+str(rule.get("room","room")).to_lower()
	if key=="lamp":return "Extinguish lantern" if on else "Light lantern"
	if key=="fruit":return "Pick a pear" if rule.crop=="Pears" else "Pick an apricot"
	return str(RELEASE[key]) if on and RELEASE.has(key) else str(TAP.get(key,""))

