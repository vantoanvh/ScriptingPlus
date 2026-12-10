--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Indexes one family of instance-backed candidates (modules or references) found under a set of roots.
        Rebuilds the whole family or applies a batch of changed objects, keeping the ordered store and the
        object lookup in step.

    Invariants:
        - An object has at most one candidate, and that candidate is in the store.
]]

const ProjectCandidates = require("./Candidates")
const Ordered = require("./OrderedCandidates")
const Precompute = require("./Precompute")

export type Kind = "Modules" | "References"

export type ObjectIndex = {
	Rebuild: (ObjectIndex, {Instance}, Precompute.Options) -> (),
	Update: (ObjectIndex, {Instance}, {Instance}, Precompute.Options) -> (),
	Clear: (ObjectIndex) -> (),
	ForEach: (ObjectIndex, (ProjectCandidates.Candidate) -> boolean) -> (),
	ForEachMatching: (ObjectIndex, string, boolean?, (ProjectCandidates.Candidate) -> boolean) -> (),
}

type ObjectIndexData = ObjectIndex & {
	Kind: Kind,
	Store: Ordered.Store,
	ByObject: {[Instance]: ProjectCandidates.Candidate},
}

const function FindRoot(Roots: {Instance}, Object: Instance): Instance?
	for _, Root in Roots do
		if Root == Object or Object:IsDescendantOf(Root) then
			return Root
		end
	end

	return nil
end

-- Replaces every candidate with the ones found under `Roots`.
const function Rebuild(self: ObjectIndex, Roots: {Instance}, Options: Precompute.Options)
	const Data = self :: ObjectIndexData
	const IsModules = Data.Kind == "Modules"
	const Candidates = if IsModules then Precompute.BuildModules(Roots, Options) else Precompute.BuildReferences(Roots, Options)

	Data.Store:Replace(Candidates, Precompute.Comparator(if IsModules then Options.ModuleSort else Options.ReferenceSort))
	table.clear(Data.ByObject)

	for _, Candidate in Candidates do
		if Candidate.Object then
			Data.ByObject[Candidate.Object] = Candidate
		end
	end
end

-- Re-evaluates only the changed objects against the current `Roots`.
const function Update(self: ObjectIndex, Objects: {Instance}, Roots: {Instance}, Options: Precompute.Options)
	const Data = self :: ObjectIndexData
	const IsModules = Data.Kind == "Modules"

	for _, Object in Objects do
		if const Previous = Data.ByObject[Object] then
			Data.Store:Remove(Previous)
			Data.ByObject[Object] = nil
		end

		const Root = FindRoot(Roots, Object)

		if not Root then
			continue
		end

		const Candidate = if IsModules
			then Precompute.BuildModuleCandidate(Object, Options)
			else Precompute.BuildReferenceCandidate(Object, Options, Root)

		if Candidate then
			Data.ByObject[Object] = Candidate
			Data.Store:Insert(Candidate)
		end
	end
end

const function Clear(self: ObjectIndex)
	const Data = self :: ObjectIndexData

	Data.Store:Clear()
	table.clear(Data.ByObject)
end

const function ForEach(self: ObjectIndex, Visit: (ProjectCandidates.Candidate) -> boolean)
	const Data = self :: ObjectIndexData

	Data.Store:ForEach(Visit)
end

const function ForEachMatching(
	self: ObjectIndex,
	SearchKey: string,
	AllowShortSearch: boolean?,
	Visit: (ProjectCandidates.Candidate) -> boolean
)
	const Data = self :: ObjectIndexData

	Data.Store:ForEachMatching(SearchKey, AllowShortSearch, Visit)
end

const function Build(Kind: Kind): ObjectIndex
	return {
		Kind = Kind,
		Store = Ordered(),
		ByObject = {},
		Rebuild = Rebuild,
		Update = Update,
		Clear = Clear,
		ForEach = ForEach,
		ForEachMatching = ForEachMatching,
	}
end

return Build
