extends RefCounted
## Hold'em with fixed bets for two to four, without a scene. Two cards each, five on the table, four
## rounds of betting. Everypony starts with the same chips and the chips are worth nothing else:
## there is no money in this game and nothing here can take any.
##
## The cards a player holds are in this dictionary and nowhere else. `view` is the only way to look:
## it gives a player her own two, and everypony's only when they have been turned up. `words` is all
## that a prompt or a bystander may hear, and it never has a held card in it, not even the speaker's.
const START := 40
const BLIND := 1
const RAISES := 3
const NAMES := ["high card","a pair","two pair","three of a kind","a straight","a flush","a full house","four of a kind","a straight flush"]
const SUITS := ["clubs","diamonds","hearts","spades"]
const RANKS := {11:"jack",12:"queen",13:"king",14:"ace"}


static func rank(card: int) -> int: return card/4+2
static func suit(card: int) -> int: return card%4
static func say(card: int) -> String: return "the %s of %s"%[RANKS.get(rank(card),str(rank(card))),SUITS[suit(card)]]
## The mesh of this card among the pub's props.
static func prop(card: int) -> String: return "Card%s%d"%["CDHS"[suit(card)],1 if rank(card)==14 else rank(card)]


static func fresh(ids: Array, chips := START) -> Dictionary:
	var seats: Array[Dictionary] = []
	for id: String in ids: seats.append({"id":id,"chips":chips,"hole":[],"in":false,"bet":0,"paid":0,"acted":false,"gone":false})
	return {"seats":seats,"phase":"idle","dealer":-1,"turn":-1,"hand":0,"street":0,"board":[],"deck":[],"bet":0,"raises":0,"shown":{},"won":{},"best":{},"away":0}


static func seat_of(game: Dictionary, id: String) -> int:
	for i: int in game.seats.size():
		if game.seats[i].id==id and not game.seats[i].gone: return i
	return -1


static func pot(game: Dictionary) -> int:
	var sum := 0
	for s: Dictionary in game.seats: sum += int(s.paid)
	return sum


static func _after(game: Dictionary, from: int, test: Callable) -> int:
	var n: int = game.seats.size()
	for k in range(1,n+1):
		var i := posmod(from+k,n)
		if test.call(game.seats[i]): return i
	return -1


# --- Dealing --------------------------------------------------------------------------------------

## Every order of the pack is as likely as any other.
static func shuffled(rng: RandomNumberGenerator) -> Array:
	var deck: Array = range(52)
	for i in range(51,0,-1):
		var j := rng.randi_range(0,i)
		var card: int = deck[i]
		deck[i] = deck[j]
		deck[j] = card
	return deck


## A new hand. False when there are not two left who can play; then the game is over.
static func deal(game: Dictionary, rng: RandomNumberGenerator) -> bool:
	if game.phase not in ["idle","done"]: return false
	var able: Callable = func(s: Dictionary) -> bool: return not s.gone and s.chips>0
	var playing: Array = game.seats.filter(able)
	if playing.size()<2:
		game.phase = "over"
		return false
	game.hand += 1
	game.deck = shuffled(rng)
	for key: String in ["shown","won","best"]: game[key] = {}
	game.board = []
	game.street = 0
	game.raises = 0
	for s: Dictionary in game.seats:
		s["in"] = able.call(s)
		s.bet = 0
		s.paid = 0
		s.acted = false
		s.hole = []
	game.dealer = _after(game,game.dealer,able)
	for round_no in 2:
		var at: int = game.dealer
		for k in playing.size():
			at = _after(game,at,able)
			game.seats[at].hole.append(game.deck.pop_back())
	# With only two, the dealer puts in the small one and speaks first.
	var small: int = game.dealer if playing.size()==2 else _after(game,game.dealer,able)
	var big := _after(game,small,able)
	game.phase = "bets"
	_pay(game.seats[small],BLIND)
	_pay(game.seats[big],BLIND*2)
	game.bet = BLIND*2
	game.turn = big
	_go(game)
	return true


static func _pay(s: Dictionary, amount: int) -> void:
	var part := clampi(amount,0,s.chips)
	s.chips -= part
	s.bet += part
	s.paid += part


# --- Betting --------------------------------------------------------------------------------------

static func unit(game: Dictionary) -> int: return BLIND*(2 if game.street<2 else 4)


static func legal(game: Dictionary, id: String) -> Array[String]:
	var i := seat_of(game,id)
	if i<0 or game.phase!="bets" or game.turn!=i: return []
	var s: Dictionary = game.seats[i]
	var owed: int = game.bet-s.bet
	var out: Array[String] = []
	out.append_array(["check"] if owed<=0 else ["fold","call"])
	var others: bool = game.seats.any(func(o: Dictionary) -> bool: return o["in"] and o!=s and o.chips>0)
	if game.raises<RAISES and s.chips>owed and others: out.append("raise")
	return out


static func act(game: Dictionary, id: String, what: String) -> bool:
	if what not in legal(game,id): return false
	var s: Dictionary = game.seats[game.turn]
	match what:
		"fold": s["in"] = false
		"call": _pay(s,game.bet-s.bet)
		"raise":
			_pay(s,game.bet+unit(game)-s.bet)
			if s.bet>game.bet:
				game.bet = s.bet
				game.raises += 1
				for other: Dictionary in game.seats: other.acted = false
	s.acted = true
	_go(game)
	return true


## She gets up. What she has put in stays in; the rest of her chips go with her.
static func leave(game: Dictionary, id: String) -> bool:
	var i := seat_of(game,id)
	if i<0: return false
	var s: Dictionary = game.seats[i]
	var live: bool = game.phase=="bets" and s["in"]
	s["in"] = false
	s.gone = true
	s.hole = []
	game.away += int(s.chips)
	s.chips = 0
	if live and (game.turn==i or game.seats.filter(func(o: Dictionary) -> bool: return o["in"]).size()<2): _go(game)
	elif game.phase!="bets" and game.seats.filter(func(o: Dictionary) -> bool: return not o.gone).size()<2: game.phase = "over"
	return true


## Whose move it is now: the next one who still owes a word, else the next card, else the end.
static func _go(game: Dictionary) -> void:
	while true:
		var left: Array = game.seats.filter(func(s: Dictionary) -> bool: return s["in"])
		if left.size()<2:
			_finish(game,left)
			return
		var able := left.filter(func(s: Dictionary) -> bool: return s.chips>0).size()
		var next := _after(game,game.turn,func(s: Dictionary) -> bool:
			return s["in"] and s.chips>0 and (s.bet<game.bet or (not s.acted and able>1)))
		if next>=0:
			game.turn = next
			return
		if game.street==3:
			_showdown(game,left)
			return
		game.street += 1
		for n in (3 if game.street==1 else 1): game.board.append(game.deck.pop_back())
		game.bet = 0
		game.raises = 0
		for s: Dictionary in game.seats:
			s.bet = 0
			s.acted = false
		game.turn = game.dealer


static func _give(game: Dictionary, s: Dictionary, chips: int) -> void:
	s.chips += chips
	game.won[s.id] = int(game.won.get(s.id,0))+chips


## Everypony else has folded: the pot is hers and her cards stay face down.
static func _finish(game: Dictionary, left: Array) -> void:
	if left.size()==1: _give(game,left[0],pot(game))
	else: game.away += pot(game)
	_close(game)


static func _showdown(game: Dictionary, left: Array) -> void:
	for s: Dictionary in left:
		game.shown[s.id] = s.hole.duplicate()
		game.best[s.id] = worth(s.hole+game.board)
	# Nopony wins more from another than she put in herself: one pot for each size of stake.
	var levels: Array = []
	for s: Dictionary in left:
		if s.paid not in levels: levels.append(s.paid)
	levels.sort()
	var under := 0
	for k in levels.size():
		var top: int = levels[k]
		var part := 0
		for s: Dictionary in game.seats: part += maxi(0,(int(s.paid) if k==levels.size()-1 else mini(s.paid,top))-under)
		var rivals: Array = left.filter(func(s: Dictionary) -> bool: return s.paid>=top)
		var high: int = rivals.map(func(s: Dictionary) -> int: return game.best[s.id]).max()
		var winners: Array = []
		var at: int = game.dealer
		for n: int in game.seats.size():
			at = posmod(at+1,game.seats.size())
			if game.seats[at] in rivals and game.best[game.seats[at].id]==high: winners.append(game.seats[at])
		# A chip that cannot be shared goes to the first on the dealer's left.
		for n in winners.size(): _give(game,winners[n],part/winners.size()+(1 if n<part%winners.size() else 0))
		under = top
	_close(game)


static func _close(game: Dictionary) -> void:
	for s: Dictionary in game.seats:
		s["in"] = false
		s.bet = 0
		s.paid = 0
		s.hole = []
	game.deck = []
	game.turn = -1
	game.bet = 0
	game.phase = "done" if game.seats.filter(func(s: Dictionary) -> bool: return not s.gone and s.chips>0).size()>1 else "over"


# --- What a hand is worth -------------------------------------------------------------------------

## The best five of up to seven cards as one number: higher beats lower, the same number shares.
static func worth(cards: Array) -> int:
	var counts := {}
	var suits := [[],[],[],[]]
	for card: int in cards:
		counts[rank(card)] = int(counts.get(rank(card),0))+1
		suits[suit(card)].append(rank(card))
	var ranks: Array = counts.keys()
	ranks.sort()
	ranks.reverse()
	for same: Array in suits:
		if same.size()<5: continue
		same.sort()
		same.reverse()
		var run := _straight(same)
		return _score(8,[run]) if run>0 else maxi(_score(5,same.slice(0,5)),_paired(counts,ranks))
	var high := _straight(ranks)
	return maxi(_paired(counts,ranks),_score(4,[high]) if high>0 else 0)


static func _paired(counts: Dictionary, ranks: Array) -> int:
	var sets: Array = ranks.filter(func(r: int) -> bool: return counts[r]>=3)
	var pairs: Array = ranks.filter(func(r: int) -> bool: return counts[r]>=2)
	var fours: Array = ranks.filter(func(r: int) -> bool: return counts[r]==4)
	var but: Callable = func(taken: Array, n: int) -> Array: return ranks.filter(func(r: int) -> bool: return r not in taken).slice(0,n)
	if not fours.is_empty(): return _score(7,[fours[0]]+but.call([fours[0]],1))
	if not sets.is_empty() and pairs.size()>1: return _score(6,[sets[0],pairs.filter(func(r: int) -> bool: return r!=sets[0])[0]])
	if not sets.is_empty(): return _score(3,[sets[0]]+but.call([sets[0]],2))
	if pairs.size()>1: return _score(2,[pairs[0],pairs[1]]+but.call([pairs[0],pairs[1]],1))
	if pairs.size()==1: return _score(1,[pairs[0]]+but.call([pairs[0]],3))
	return _score(0,ranks.slice(0,5))


static func _straight(ranks: Array) -> int:
	for high in range(14,4,-1):
		if range(5).all(func(k: int) -> bool: return (14 if high-k==1 else high-k) in ranks): return high
	return 0


static func _score(sort: int, ranks: Array) -> int:
	var out := sort
	for k in 5: out = out*15+(int(ranks[k]) if k<ranks.size() else 0)
	return out


static func hand_name(score: int) -> String: return NAMES[score/759375]


# --- Who may see what -----------------------------------------------------------------------------

## All that this player may know. A pony decides from this and nothing else.
static func view(game: Dictionary, id: String) -> Dictionary:
	var i := seat_of(game,id)
	var seats: Array[Dictionary] = []
	for s: Dictionary in game.seats:
		if not s.gone: seats.append({"id":s.id,"chips":s.chips,"bet":s.bet,"in":s["in"]})
	return {"me":id,"hole":game.seats[i].hole.duplicate() if i>=0 else [],"board":game.board.duplicate(),"pot":pot(game),"phase":game.phase,"street":game.street,
		"owed":maxi(0,game.bet-game.seats[i].bet) if i>=0 else 0,"unit":unit(game),"seats":seats,"turn":game.seats[game.turn].id if game.turn>=0 else "",
		"legal":legal(game,id),"shown":game.shown.duplicate(true),"won":game.won.duplicate()}


## What may be said aloud or put into a prompt. `title` turns an id into a name.
static func words(game: Dictionary, title: Callable) -> String:
	if game.phase in ["idle","over"] and game.won.is_empty(): return ""
	var out: Array[String] = []
	if not game.board.is_empty(): out.append("On the table: %s."%", ".join(game.board.map(func(c: int) -> String: return say(c))))
	if game.phase=="bets": out.append("There are %d chips in the pot and it is %s's turn."%[pot(game),title.call(game.seats[game.turn].id)])
	for id: String in game.won:
		out.append("%s took %d chips%s."%[title.call(id),game.won[id]," with "+hand_name(game.best[id]) if game.best.has(id) else ""])
	return " ".join(out)


# --- A pony's own judgement -----------------------------------------------------------------------

## `nerve` 0..1 is how readily she pays to see and how often she pretends. Only from her `view`.
static func choose(seen: Dictionary, nerve: float, rng: RandomNumberGenerator, tries := 60) -> String:
	var can: Array = seen.legal
	if can.is_empty(): return ""
	var rivals: int = seen.seats.filter(func(s: Dictionary) -> bool: return s["in"] and s.id!=seen.me).size()
	var share := chance(seen,rivals,rng,tries)
	var fair := 1./(rivals+1.)
	if "raise" in can and (share>fair*1.4+(1.-nerve)*.06 or rng.randf()<nerve*.09): return "raise"
	if "check" in can: return "check"
	var price: float = float(seen.owed)/maxf(1.,seen.pot+seen.owed)
	return "call" if share+nerve*.07>price*1.05 else "fold"


## How often her cards would win if the rest of the pack fell any way it liked.
static func chance(seen: Dictionary, rivals: int, rng: RandomNumberGenerator, tries: int) -> float:
	var known: Array = seen.hole+seen.board
	var pack: Array = range(52).filter(func(c: int) -> bool: return c not in known)
	var won := 0.
	for n in tries:
		var need: int = 5-seen.board.size()+rivals*2
		for i in need:
			var j := rng.randi_range(i,pack.size()-1)
			var card: int = pack[i]
			pack[i] = pack[j]
			pack[j] = card
		var board: Array = seen.board+pack.slice(0,5-seen.board.size())
		var mine := worth(seen.hole+board)
		var best := 0
		for k in rivals: best = maxi(best,worth(pack.slice(need-(k+1)*2,need-k*2)+board))
		won += 1. if mine>best else .5 if mine==best else 0.
	return won/tries
