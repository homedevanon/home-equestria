extends RefCounted
## Stand-up for the pub's open stage. Every line was written by hand and is told as it stands:
## nothing here comes from a model or goes to one. A turn is a hello, three bits and a goodnight.
## `kind` is what a listener does or does not care for; `for` keeps a bit to those who could tell it.
const KINDS := ["dry","groan","town","daft"]
const BITS := [
	{"kind":"dry","told":["I bought a clock from the market. It stopped the same day.","So twice a day it's doing better than I am."]},
	{"kind":"dry","told":["Mother said I could be anything I wanted.","So I'm late."]},
	{"kind":"dry","told":["The doctor told me to cut down on hay. I asked by how much.","She said I could start by leaving the field."]},
	{"kind":"dry","told":["I keep a diary. I sat down last night and read the whole thing.","Eleven years. Nice weather, mostly."]},
	{"kind":"groan","told":["I asked the baker what was in the Monday pie.","She said, \"Sunday.\""]},
	{"kind":"groan","told":["I put a sign on my old wagon that said it was a steal.","Went out this morning. Somepony had read it."]},
	{"kind":"groan","told":["I lost the hay stacking contest again. It was very close.","Came right down to the last straw."]},
	{"kind":"groan","told":["I planted a clock in the garden. Nothing for weeks.","Then the thyme came up."]},
	{"kind":"town","told":["You ever wave back at somepony, and she wasn't waving at you?","That's how I came to live here. I had to pretend I was moving in."]},
	{"kind":"town","told":["Everypony in this town says, \"Drop by any time.\"","I dropped by any time. It turns out they meant Saturday."]},
	{"kind":"town","told":["There are two kinds of pony at the well. One says, \"No, please, after you.\"","The other one's still there. Somepony should take her a sandwich."]},
	{"kind":"town","told":["My neighbour borrowed a cup of sugar. That was in spring.","I've stopped waiting for the sugar. I'd like the cup."]},
	{"kind":"daft","told":["My oven has two settings.","\"Not yet\", and \"Who gave you an oven?\""]},
	{"kind":"daft","told":["I took up trotting for my health.","It's faster than me. I can see it from here, though."]},
	{"kind":"daft","told":["I taught my chickens to line up by height.","They're the same height. It takes them all day."]},
	{"kind":"daft","told":["I had a staring contest with a turnip.","Best of three. I don't want to talk about it."]},
	{"kind":"daft","for":"pegasus","told":["Ponies ask me what it's like to sleep on a cloud.","It's lovely. Right up until somepony needs it to rain."]},
	{"kind":"town","for":"pegasus","told":["I did a day on the weather team. They asked me for a light shower.","So. I'm sorry about your roofs."]},
	{"kind":"dry","for":"unicorn","told":["I can lift a whole piano without touching it.","Can't find my keys, though."]},
	{"kind":"daft","for":"unicorn","told":["I learned a spell for finding lost things.","It's in a book. I'll let you know."]},
	{"kind":"town","for":"earth","told":["A unicorn floats it. A pegasus flies it up. I put it on my back and carry it.","Guess which one of us gets invited on moving day."]},
	{"kind":"dry","for":"earth","told":["I put up every shelf on our street.","The other two kinds keep asking me to come and reach them."]},
]
const HELLO := {
	"bold":["Evening, everypony. I've got one minute. I counted the jokes, and it's enough.","Evening. They said somepony should get up here, and I heard \"somepony\"."],
	"plain":["Evening. I'll be quick. So will the good part.","Hello. I've told these to my mirror, and she's a tough crowd."],
	"shy":["Um. Hello. I said I'd do this if nopony else did. So thank you all for that.","Hello. If I stop talking, that was the end."],
}
## Said once, after a bit that nopony liked.
const FLAT := ["No? That one went better at home.","That's all right. I didn't think so either.","I'll put that one back."]
const BYE := {
	"warm":["That's my minute. You've been lovely. Goodnight.","That's me. Go on, somepony else have a go."],
	"split":["That's my minute. Half of you were wonderful. You know which half.","That's me. I'll take the side of the room that laughed, thanks. Goodnight."],
	"quiet":["Well, that's my minute. If anypony asks, I was never here.","That's me. Thank you for sitting so still."],
	"empty":["Goodnight, chairs."],
}


static func pick(from: Array, rng: RandomNumberGenerator) -> String: return from[rng.randi_range(0,from.size()-1)]


## Three bits of at least two kinds, leaning to the kind she tells best.
static func turn(breed: String, best: String, rng: RandomNumberGenerator) -> Array:
	var own: Array = []
	var other: Array = []
	for bit: Dictionary in BITS:
		if bit.get("for",breed)!=breed: continue
		(own if bit.kind==best else other).append(bit)
	var first: Dictionary = own.pop_at(rng.randi_range(0,own.size()-1))
	var second: Dictionary = other.pop_at(rng.randi_range(0,other.size()-1))
	var third: Dictionary = own.pop_at(rng.randi_range(0,own.size()-1))
	return [first,second,third] if rng.randf()<.5 else [second,first,third]


## How long a line stays up: time to read it, never less than a breath.
static func seconds(text: String) -> float: return clampf(1.3+text.length()*.052,2.4,6.4)
