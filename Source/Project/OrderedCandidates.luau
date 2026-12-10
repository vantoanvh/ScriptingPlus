--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
	Purpose:
		Maintains ordered candidate chunks and a substring search index.
		Keeps structural updates local while accelerating selective autocomplete queries.
		Stable treap nodes avoid shifting every later chunk after local changes.

	Invariants:
		- A trigram's candidate list exists only once a query has read it, and from then on holds every
		  stored candidate whose search key contains the trigram, possibly more than once.
		- An overflowing trigram has no list; its queries fall back to the other trigrams or a linear scan.
]]

const ProjectCandidates = require("./Candidates")
const MatchesQuery = require("@Shared/Search")

const MaxChunkSize = 96
const MinChunkSize = 24
const SearchScanThreshold = 256

export type Comparator = (ProjectCandidates.Candidate, ProjectCandidates.Candidate) -> boolean

type Chunk = {ProjectCandidates.Candidate}

type Node = {
	Id: number,
	Priority: number,
	Items: Chunk,
	Max: ProjectCandidates.Candidate,
	Left: Node?,
	Right: Node?,
	Previous: Node?,
	Next: Node?,
}

export type Store = {
	Replace: (Store, {ProjectCandidates.Candidate}, Comparator) -> (),
	Insert: (Store, ProjectCandidates.Candidate) -> (),
	Remove: (Store, ProjectCandidates.Candidate) -> boolean,
	Clear: (Store) -> (),
	ForEach: (Store, (ProjectCandidates.Candidate) -> boolean) -> (),
	ForEachMatching: (Store, string, boolean?, (ProjectCandidates.Candidate) -> boolean) -> (),
}

type StoreData = {
	Root: Node?,
	First: Node?,
	Last: Node?,
	Nodes: {[number]: Node},
	Locations: {[ProjectCandidates.Candidate]: vector},
	SearchTrigrams: {[string]: {ProjectCandidates.Candidate}},
	SearchOverflow: {[string]: boolean},
	Before: Comparator,
	NextId: number,
}

-- Adds the candidate to the trigram lists queries have already built; the others are built on demand.
const function AddSearchCandidate(self: StoreData, Candidate: ProjectCandidates.Candidate)
	const SearchKey = Candidate.SearchKey
	const Length = #SearchKey

	if Length < 3 then
		return
	end

	for Index = 1, Length - 2 do
		const Trigram = string.sub(SearchKey, Index, Index + 2)
		const Candidates = self.SearchTrigrams[Trigram]

		if not Candidates then
			continue
		end

		Candidates[#Candidates + 1] = Candidate

		if #Candidates > SearchScanThreshold then
			self.SearchTrigrams[Trigram] = nil
			self.SearchOverflow[Trigram] = true
		end
	end
end

const function RemoveSearchCandidate(self: StoreData, Candidate: ProjectCandidates.Candidate)
	const SearchKey = Candidate.SearchKey
	const Length = #SearchKey

	if Length < 3 then
		return
	end

	for Index = 1, Length - 2 do
		const Trigram = string.sub(SearchKey, Index, Index + 2)
		const Candidates = self.SearchTrigrams[Trigram]

		if Candidates then
			const CandidateIndex = table.find(Candidates, Candidate)

			if CandidateIndex then
				table.remove(Candidates, CandidateIndex)
			end
		end
	end
end

-- Returns the candidates whose search key contains the trigram, or nil when too many do.
const function ReadTrigram(self: StoreData, Trigram: string): {ProjectCandidates.Candidate}?
	if const Candidates = self.SearchTrigrams[Trigram] then
		return Candidates
	elseif self.SearchOverflow[Trigram] then
		return nil
	end

	const Candidates: {ProjectCandidates.Candidate} = {}
	local Node = self.First

	while Node do
		for _, Candidate in Node.Items do
			if string.find(Candidate.SearchKey, Trigram, 1, true) then
				if #Candidates == SearchScanThreshold then
					self.SearchOverflow[Trigram] = true

					return nil
				end

				Candidates[#Candidates + 1] = Candidate
			end
		end

		Node = Node.Next
	end

	self.SearchTrigrams[Trigram] = Candidates

	return Candidates
end

const function GetPriority(Id: number): number
	return bit32.bxor(Id * 1103515245 + 12345, Id * 1664525 + 1013904223)
end

const function IsBeforeNode(Left: Node, Right: Node, Before: Comparator): boolean
	if Before(Left.Max, Right.Max) then
		return true
	elseif Before(Right.Max, Left.Max) then
		return false
	end

	return Left.Id < Right.Id
end

const function Merge(Left: Node?, Right: Node?): Node?
	if not Left then
		return Right
	elseif not Right then
		return Left
	end

	if Left.Priority > Right.Priority then
		Left.Right = Merge(Left.Right, Right)

		return Left
	end

	Right.Left = Merge(Left, Right.Left)

	return Right
end

const function Split(Root: Node?, Node: Node, Before: Comparator): (Node?, Node?)
	if not Root then
		return nil, nil
	elseif IsBeforeNode(Root, Node, Before) then
		const Left, Right = Split(Root.Right, Node, Before)

		Root.Right = Left

		return Root, Right
	end

	const Left, Right = Split(Root.Left, Node, Before)

	Root.Left = Right

	return Left, Root
end

const function InsertRoot(Root: Node?, Node: Node, Before: Comparator): Node
	if not Root then
		return Node
	end

	if Node.Priority > Root.Priority then
		const Left, Right = Split(Root, Node, Before)

		Node.Left = Left
		Node.Right = Right

		return Node
	elseif IsBeforeNode(Node, Root, Before) then
		Root.Left = InsertRoot(Root.Left, Node, Before)

		return Root
	end

	Root.Right = InsertRoot(Root.Right, Node, Before)

	return Root
end

const function RemoveRoot(Root: Node?, Target: Node, Before: Comparator): Node?
	if not Root then
		return nil
	elseif Root == Target then
		return Merge(Root.Left, Root.Right)
	elseif IsBeforeNode(Target, Root, Before) then
		Root.Left = RemoveRoot(Root.Left, Target, Before)
	else
		Root.Right = RemoveRoot(Root.Right, Target, Before)
	end

	return Root
end

const function FindChunk(Root: Node?, Candidate: ProjectCandidates.Candidate, Before: Comparator): Node?
	local Current = Root
	local First: Node? = nil
	local Last: Node? = nil

	while Current do
		Last = Current

		if Before(Candidate, Current.Max) then
			First = Current
			Current = Current.Left
		elseif Before(Current.Max, Candidate) then
			Current = Current.Right
		else
			return Current
		end
	end

	return First or Last
end

const function FindPrevious(Root: Node?, Target: Node, Before: Comparator): Node?
	local Current = Root
	local Previous: Node? = nil

	while Current do
		if Current == Target then
			Current = Current.Left

			while Current and Current.Right do
				Current = Current.Right
			end

			return Current or Previous
		elseif IsBeforeNode(Current, Target, Before) then
			Previous = Current
			Current = Current.Right
		else
			Current = Current.Left
		end
	end

	return Previous
end

const function FindNext(Root: Node?, Target: Node, Before: Comparator): Node?
	local Current = Root
	local Next: Node? = nil

	while Current do
		if Current == Target then
			Current = Current.Right

			while Current and Current.Left do
				Current = Current.Left
			end

			return Current or Next
		elseif IsBeforeNode(Target, Current, Before) then
			Next = Current
			Current = Current.Left
		else
			Current = Current.Right
		end
	end

	return Next
end

const function UpdateLocations(self: StoreData, Node: Node, StartIndex: number)
	for Index = StartIndex, #Node.Items do
		self.Locations[Node.Items[Index]] = vector.create(Node.Id, Index, 0)
	end
end

const function UnlinkNode(self: StoreData, Node: Node)
	const Previous = Node.Previous
	const Next = Node.Next

	if Previous then
		Previous.Next = Next
	else
		self.First = Next
	end

	if Next then
		Next.Previous = Previous
	else
		self.Last = Previous
	end

	Node.Previous = nil
	Node.Next = nil
end

const function LinkNode(self: StoreData, Node: Node)
	const Previous = FindPrevious(self.Root, Node, self.Before)
	const Next = FindNext(self.Root, Node, self.Before)

	Node.Previous = Previous
	Node.Next = Next

	if Previous then
		Previous.Next = Node
	else
		self.First = Node
	end

	if Next then
		Next.Previous = Node
	else
		self.Last = Node
	end
end

const function NewNode(self: StoreData, Items: Chunk): Node
	self.NextId += 1

	return {
		Id = self.NextId,
		Priority = GetPriority(self.NextId),
		Items = Items,
		Max = Items[#Items],
		Left = nil,
		Right = nil,
		Previous = nil,
		Next = nil,
	}
end

const function InsertNode(self: StoreData, Node: Node)
	self.Root = InsertRoot(self.Root, Node, self.Before)
	self.Nodes[Node.Id] = Node
	LinkNode(self, Node)
end

const function RemoveNode(self: StoreData, Node: Node)
	self.Root = RemoveRoot(self.Root, Node, self.Before)
	UnlinkNode(self, Node)
	self.Nodes[Node.Id] = nil
	Node.Left = nil
	Node.Right = nil
end

const function RekeyNode(self: StoreData, Node: Node, Max: ProjectCandidates.Candidate)
	if Node.Max == Max then
		return
	end

	UnlinkNode(self, Node)
	self.Root = RemoveRoot(self.Root, Node, self.Before)
	Node.Max = Max
	Node.Left = nil
	Node.Right = nil
	self.Root = InsertRoot(self.Root, Node, self.Before)
	LinkNode(self, Node)
end

const function FindIndex(self: StoreData, Node: Node, Candidate: ProjectCandidates.Candidate): number
	local Low = 1
	local High = #Node.Items + 1

	while Low < High do
		const Middle = (Low + High) // 2

		if self.Before(Candidate, Node.Items[Middle]) then
			High = Middle
		else
			Low = Middle + 1
		end
	end

	return Low
end

const function SplitChunk(self: StoreData, Node: Node)
	const Count = #Node.Items

	if Count <= MaxChunkSize then
		return
	end

	const SplitIndex = Count // 2
	const RightItems = table.move(Node.Items, SplitIndex + 1, Count, 1, table.create(Count - SplitIndex) :: Chunk)

	for Index = Count, SplitIndex + 1, -1 do
		Node.Items[Index] = nil
	end

	RekeyNode(self, Node, Node.Items[#Node.Items])

	const Right = NewNode(self, RightItems)

	InsertNode(self, Right)
	UpdateLocations(self, Right, 1)
end

-- Moves every candidate of Source, the chunk right after Target, to the end of Target.
const function MergeChunks(self: StoreData, Target: Node, Source: Node)
	const OldCount = #Target.Items

	RemoveNode(self, Source)
	table.move(Source.Items, 1, #Source.Items, OldCount + 1, Target.Items)
	RekeyNode(self, Target, Target.Items[#Target.Items])
	UpdateLocations(self, Target, OldCount + 1)
end

const function MergeSmallChunk(self: StoreData, Node: Node)
	if #Node.Items >= MinChunkSize then
		return
	end

	const Next = Node.Next
	const Previous = Node.Previous

	if Next and #Node.Items + #Next.Items <= MaxChunkSize then
		MergeChunks(self, Node, Next)
	elseif Previous and #Previous.Items + #Node.Items <= MaxChunkSize then
		MergeChunks(self, Previous, Node)
	end
end

const function Clear(self: Store)
	const Data = self :: StoreData

	Data.Root = nil
	Data.First = nil
	Data.Last = nil
	table.clear(Data.Nodes)
	table.clear(Data.Locations)
	table.clear(Data.SearchTrigrams)
	table.clear(Data.SearchOverflow)
	Data.NextId = 0
end

-- Candidates must already be in Before's order.
const function Replace(self: Store, Candidates: {ProjectCandidates.Candidate}, Before: Comparator)
	const Data = self :: StoreData

	Clear(self)
	Data.Before = Before

	for Start = 1, #Candidates, MaxChunkSize do
		const Stop = math.min(Start + MaxChunkSize - 1, #Candidates)
		const Node = NewNode(Data, table.move(Candidates, Start, Stop, 1, table.create(Stop - Start + 1) :: Chunk))

		InsertNode(Data, Node)
		UpdateLocations(Data, Node, 1)
	end
end

const function Insert(self: Store, Candidate: ProjectCandidates.Candidate)
	const Data = self :: StoreData
	local Node = FindChunk(Data.Root, Candidate, Data.Before)

	if not Node then
		Node = NewNode(Data, {Candidate})
		InsertNode(Data, Node)
		UpdateLocations(Data, Node, 1)
		AddSearchCandidate(Data, Candidate)

		return
	end

	const Index = FindIndex(Data, Node, Candidate)

	table.insert(Node.Items, Index, Candidate)
	UpdateLocations(Data, Node, Index)
	RekeyNode(Data, Node, Node.Items[#Node.Items])
	SplitChunk(Data, Node)
	AddSearchCandidate(Data, Candidate)
end

const function Remove(self: Store, Candidate: ProjectCandidates.Candidate): boolean
	const Data = self :: StoreData
	const Location = Data.Locations[Candidate]

	if not Location then
		return false
	end

	const Node = Data.Nodes[Location.x]
	const Index = Location.y

	table.remove(Node.Items, Index)
	Data.Locations[Candidate] = nil
	RemoveSearchCandidate(Data, Candidate)

	if #Node.Items == 0 then
		RemoveNode(Data, Node)

		return true
	end

	UpdateLocations(Data, Node, Index)
	RekeyNode(Data, Node, Node.Items[#Node.Items])
	MergeSmallChunk(Data, Node)

	return true
end

const function ForEach(self: Store, Visit: (ProjectCandidates.Candidate) -> boolean)
	const Data = self :: StoreData
	local Node = Data.First

	while Node do
		for _, Candidate in Node.Items do
			if Visit(Candidate) then
				return
			end
		end

		Node = Node.Next
	end
end

const function ForEachLinearMatching(
	Data: StoreData,
	SearchKey: string,
	AllowShortSearch: boolean?,
	Visit: (ProjectCandidates.Candidate) -> boolean
)
	local Node = Data.First

	while Node do
		for _, Candidate in Node.Items do
			if MatchesQuery(Candidate.SearchKey, SearchKey, AllowShortSearch) and Visit(Candidate) then
				return
			end
		end

		Node = Node.Next
	end
end

const function ForEachMatching(
	self: Store,
	SearchKey: string,
	AllowShortSearch: boolean?,
	Visit: (ProjectCandidates.Candidate) -> boolean
)
	const Data = self :: StoreData

	if #SearchKey < 3 then
		ForEachLinearMatching(Data, SearchKey, AllowShortSearch, Visit)

		return
	end

	local Smallest: {ProjectCandidates.Candidate}? = nil

	for Index = 1, #SearchKey - 2 do
		const Candidates = ReadTrigram(Data, string.sub(SearchKey, Index, Index + 2))

		if not Candidates then
			continue
		elseif #Candidates == 0 then
			return
		elseif not Smallest or #Candidates < #Smallest then
			Smallest = Candidates
		end
	end

	if not Smallest then
		ForEachLinearMatching(Data, SearchKey, AllowShortSearch, Visit)

		return
	end

	const Chosen: {ProjectCandidates.Candidate} = Smallest
	const Seen: {[ProjectCandidates.Candidate]: boolean} = {}
	const Ordered = table.create(#Chosen) :: {ProjectCandidates.Candidate}

	for _, Candidate in Chosen do
		if not Seen[Candidate] then
			Seen[Candidate] = true
			Ordered[#Ordered + 1] = Candidate
		end
	end

	table.sort(Ordered, Data.Before)

	for _, Candidate in Ordered do
		if MatchesQuery(Candidate.SearchKey, SearchKey, AllowShortSearch) and Visit(Candidate) then
			return
		end
	end
end

const function DefaultBefore(Left: ProjectCandidates.Candidate, Right: ProjectCandidates.Candidate): boolean
	return false
end

const function Build(): Store
	return {
		Root = nil,
		First = nil,
		Last = nil,
		Nodes = {},
		Locations = {},
		SearchTrigrams = {},
		SearchOverflow = {},
		Before = DefaultBefore,
		NextId = 0,
		Replace = Replace,
		Insert = Insert,
		Remove = Remove,
		Clear = Clear,
		ForEach = ForEach,
		ForEachMatching = ForEachMatching,
	}
end

return Build
