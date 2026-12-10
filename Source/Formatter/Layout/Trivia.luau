--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Reads and replaces the trivia at the edges of any node: the leading trivia of its first token and the
        trailing trivia of its last, and answers questions about comments inside nodes.

    Invariants:
        - Nodes are copied along the path to the changed token; the given node is never changed.

    Design Notes:
        StyLua implements this per node type; here one walk over Tree.Fields serves every node, with StyLua's two
        exceptions kept: a function's leading trivia belongs to its `function` (or `local`/`const`) keyword, not to
        its attributes, and a list's trailing trivia belongs to its last item, not to a trailing separator.
        Comment searches take "Single", "Multiline" or "All".
]]

const Style = require("./Style")
const Space = require("./Space")
const Tree = require("@Formatter/Syntax/Tree")

type Context = Style.Context
type Shape = Space.Shape
type Token = Tree.Token
type Trivia = Tree.Trivia

export type Search = "Single" | "Multiline" | "All"

type Map = (Token) -> Token

-- Kinds whose leading trivia sits after their attributes.
const AttributedKinds = {
	Function = "Function",
	LocalFunction = "Keyword",
	FunctionDeclaration = "Function",
}

-- The fields of a node kind searched for an edge token, in order from that edge.
const function EdgeFields(Kind: string, Last: boolean): {string}
	const Fields = Tree.Fields[Kind]

	const Start = AttributedKinds[Kind]

	if Last or not Start then
		return Fields
	end

	return {Start, table.unpack(Fields, (table.find(Fields, Start) :: number) + 1)}
end

const EdgeCache: {[string]: {string}} = {}

const function CachedEdgeFields(Kind: string, Last: boolean): {string}
	const Key = if Last then `{Kind}>` else Kind
	local Fields = EdgeCache[Key]

	if not Fields then
		Fields = EdgeFields(Kind, Last)

		if Last then
			const Reversed: {string} = {}

			for Index = #Fields, 1, -1 do
				table.insert(Reversed, Fields[Index])
			end

			Fields = Reversed
		end

		EdgeCache[Key] = Fields
	end

	return Fields :: {string}
end

-- The token at an edge of Value: first (Last false) or last, by the rules above.
const function EdgeToken(Value: unknown, Last: boolean): Token?
	if type(Value) ~= "table" then
		return nil
	end

	const Data = Value :: {[string]: unknown}

	if Data.Leading ~= nil then
		return Value :: Token
	end

	const Kind = Data.Kind :: string?

	if Kind == nil then
		const Items = Value :: {unknown}

		for Position = if Last then #Items else 1, if Last then 1 else #Items, if Last then -1 else 1 do
			const Found = EdgeToken(Items[Position], Last)

			if Found then
				return Found
			end
		end

		return nil
	elseif Kind == "List" then
		const List = Value :: Tree.List<unknown>

		if Last then
			return EdgeToken(List.Items[#List.Items], true)
		end

		return EdgeToken(List.Items[1], false)
	elseif Kind == "Block" then
		return if Last then Tree.LastToken(Value) else Tree.FirstToken(Value)
	end

	for _, Field in CachedEdgeFields(Kind, Last) do
		const Found = EdgeToken(Data[Field], Last)

		if Found then
			return Found
		end
	end

	return nil
end

-- A copy of Value with its edge token replaced by Map(token), and whether Value had one.
const function MapEdge(Value: unknown, Last: boolean, Map: Map): (unknown, boolean)
	if type(Value) ~= "table" then
		return Value, false
	end

	const Data = Value :: {[string]: unknown}

	if Data.Leading ~= nil then
		return Map(Value :: Token), true
	end

	const Kind = Data.Kind :: string?

	if Kind == nil then
		const Items = Value :: {unknown}

		for Position = if Last then #Items else 1, if Last then 1 else #Items, if Last then -1 else 1 do
			const Mapped, Found = MapEdge(Items[Position], Last, Map)

			if Found then
				const Copy = table.clone(Items)

				Copy[Position] = Mapped

				return Copy, true
			end
		end

		return Value, false
	elseif Kind == "List" then
		const List = Value :: Tree.List<unknown>
		const Position = if Last then #List.Items else 1

		if Position == 0 then
			return Value, false
		end

		const Mapped, Found = MapEdge(List.Items[Position], Last, Map)

		if not Found then
			return Value, false
		end

		const Items = table.clone(List.Items)

		Items[Position] = Mapped

		return {Kind = "List", Items = Items, Separators = List.Separators} :: Tree.List<unknown>, true
	elseif Kind ~= "Block" then
		for _, Field in CachedEdgeFields(Kind, Last) do
			const Mapped, Found = MapEdge(Data[Field], Last, Map)

			if Found then
				const Copy = table.clone(Data)

				Copy[Field] = Mapped

				return Copy, true
			end
		end

		return Value, false
	end

	const Block = Value :: Tree.Block
	const Copy = table.clone(Block)

	if Last then
		if Copy.LastSemicolon then
			Copy.LastSemicolon = Map(Copy.LastSemicolon)

			return Copy, true
		elseif Copy.Last then
			Copy.Last = (MapEdge(Copy.Last, true, Map)) :: Tree.LastStatement

			return Copy, true
		end

		const Count = #Copy.Statements

		if Count == 0 then
			return Block, false
		end

		const Semicolon = Copy.Semicolons[Count]

		if Semicolon then
			Copy.Semicolons = table.clone(Copy.Semicolons)
			Copy.Semicolons[Count] = Map(Semicolon)
		else
			Copy.Statements = table.clone(Copy.Statements)
			Copy.Statements[Count] = (MapEdge(Copy.Statements[Count], true, Map)) :: Tree.Statement
		end

		return Copy, true
	end

	if #Copy.Statements > 0 then
		Copy.Statements = table.clone(Copy.Statements)
		Copy.Statements[1] = (MapEdge(Copy.Statements[1], false, Map)) :: Tree.Statement

		return Copy, true
	elseif Copy.Last then
		Copy.Last = (MapEdge(Copy.Last, false, Map)) :: Tree.LastStatement

		return Copy, true
	end

	return Block, false
end

-- Updating

const function WithTokenTrivia(Token: Token, Leading: {Trivia}?, Trailing: {Trivia}?): Token
	const Copy = table.clone(Token)

	if Leading then
		Copy.Leading = Leading
	end

	if Trailing then
		Copy.Trailing = Trailing
	end

	return Copy
end

const function Concat(First: {Trivia}, Second: {Trivia}): {Trivia}
	const Result = table.clone(First)

	table.move(Second, 1, #Second, #Result + 1, Result)

	return Result
end

-- Node with the leading trivia of its first token replaced by Trivia.
const function WithLeading<T>(Node: T, Trivia: {Trivia}): T
	return (MapEdge(Node, false, function(Token: Token): Token
		return WithTokenTrivia(Token, Trivia, nil)
	end)) :: T
end

-- Node with the trailing trivia of its last token replaced by Trivia.
const function WithTrailing<T>(Node: T, Trivia: {Trivia}): T
	return (MapEdge(Node, true, function(Token: Token): Token
		return WithTokenTrivia(Token, nil, Trivia)
	end)) :: T
end

-- Node with Trivia added after the leading trivia of its first token.
const function AppendLeading<T>(Node: T, Trivia: {Trivia}): T
	return (MapEdge(Node, false, function(Token: Token): Token
		return WithTokenTrivia(Token, Concat(Token.Leading, Trivia), nil)
	end)) :: T
end

-- Node with Trivia added after the trailing trivia of its last token.
const function AppendTrailing<T>(Node: T, Trivia: {Trivia}): T
	return (MapEdge(Node, true, function(Token: Token): Token
		return WithTokenTrivia(Token, nil, Concat(Token.Trailing, Trivia))
	end)) :: T
end

const function Strip<T>(Node: T): T
	return WithTrailing(WithLeading(Node, {}), {})
end

const function StripLeading<T>(Node: T): T
	return WithLeading(Node, {})
end

const function StripTrailing<T>(Node: T): T
	return WithTrailing(Node, {})
end

-- Reading

-- The leading trivia of Node's first token; the list is the token's own and must not be changed.
const function Leading(Node: unknown): {Trivia}
	const Token = EdgeToken(Node, false)

	return if Token then Token.Leading else {}
end

-- The trailing trivia of Node's last token; the list is the token's own and must not be changed.
const function Trailing(Node: unknown): {Trivia}
	const Token = EdgeToken(Node, true)

	return if Token then Token.Trailing else {}
end

const function IsComment(Trivia: Trivia): boolean
	return Trivia.Kind == "Comment" or Trivia.Kind == "BlockComment"
end

const function Matches(Trivia: Trivia, Search: Search): boolean
	if Search == "Single" then
		return Trivia.Kind == "Comment"
	elseif Search == "Multiline" then
		return Trivia.Kind == "BlockComment"
	end

	return IsComment(Trivia)
end

const function IsWhitespace(Trivia: Trivia): boolean
	return Trivia.Kind == "Whitespace"
end

-- Whether Trivia is whitespace holding a new line.
const function IsNewLine(Trivia: Trivia): boolean
	return Trivia.Kind == "Whitespace" and string.find(Trivia.Text, "\n", 1, true) ~= nil
end

const function ContainsNewLine(List: {Trivia}): boolean
	for _, Item in List do
		if IsNewLine(Item) then
			return true
		end
	end

	return false
end

const function ContainsMatch(List: {Trivia}, Search: Search): boolean
	for _, Item in List do
		if Matches(Item, Search) then
			return true
		end
	end

	return false
end

-- The comments of List, a single-line comment without a `\r` at its end.
const function Comments(List: {Trivia}, Search: Search?): {Trivia}
	const Result: {Trivia} = {}

	for _, Item in List do
		if Matches(Item, Search or "All") then
			if Item.Kind == "Comment" and string.byte(Item.Text, -1) == 13 then
				table.insert(Result, {Kind = "Comment", Text = (string.gsub(Item.Text, "%s+$", "")), Start = 0, End = 0} :: Trivia)
			else
				table.insert(Result, Item)
			end
		end
	end

	return Result
end

-- The comments of List, each preceded by a space.
const function SpacePrefixedComments(List: {Trivia}, Search: Search?): {Trivia}
	const Result: {Trivia} = {}

	for _, Comment in Comments(List, Search) do
		table.insert(Result, Style.Spaces(1))
		table.insert(Result, Comment)
	end

	return Result
end

const function HasLeadingComments(Node: unknown, Search: Search): boolean
	return ContainsMatch(Leading(Node), Search)
end

const function HasTrailingComments(Node: unknown, Search: Search): boolean
	return ContainsMatch(Trailing(Node), Search)
end

const function LeadingComments(Node: unknown): {Trivia}
	return Comments(Leading(Node))
end

-- The trailing comments of Node matching Search (all by default), each preceded by a space.
const function TrailingComments(Node: unknown, Search: Search?): {Trivia}
	return SpacePrefixedComments(Trailing(Node), Search)
end

-- Node without its leading trivia, and the comments in that trivia.
const function TakeLeadingComments<T>(Node: T): (T, {Trivia})
	return WithLeading(Node, {}), LeadingComments(Node)
end

-- Node without its trailing trivia, and that trivia.
const function TakeTrailingTrivia<T>(Node: T): (T, {Trivia})
	return WithTrailing(Node, {}), Trailing(Node)
end

-- Node without its trailing trivia, and the comments in that trivia, each preceded by a space.
const function TakeTrailingComments<T>(Node: T): (T, {Trivia})
	return WithTrailing(Node, {}), TrailingComments(Node)
end

const function TokenContainsComments(Token: Token, Search: Search?): boolean
	const Wanted = Search or "All"

	return ContainsMatch(Token.Leading, Wanted) or ContainsMatch(Token.Trailing, Wanted)
end

-- Whether any token of Node has a comment matching Search (all by default) around it.
const function ContainsComments(Node: unknown, Search: Search?): boolean
	const Wanted = Search or "All"

	return Tree.Walk(Node, function(Token: Token): boolean?
		return TokenContainsComments(Token, Wanted)
	end)
end

-- Whether Value (a node or text) prints on more than one line.
const function SpansMultipleLines(Value: unknown): boolean
	return #Space.Lines(if type(Value) == "string" then Value else Tree.Print(Value)) > 1
end

-- Whether Node has comments inside it that would end up between its parts: StyLua's HasInlineComments, which
-- only expressions answer.
const function HasInlineComments(Node: unknown): boolean
	if type(Node) ~= "table" then
		return false
	end

	const Kind = (Node :: {[string]: unknown}).Kind

	if Kind == "Binary" then
		const Binary = Node :: Tree.Binary

		return TokenContainsComments(Binary.Operator, "Single")
			or HasTrailingComments(Binary.Left, "Single")
			or HasLeadingComments(Binary.Right, "Single")
			or HasInlineComments(Binary.Left)
			or HasInlineComments(Binary.Right)
	elseif Kind == "Unary" then
		const Unary = Node :: Tree.Unary

		return TokenContainsComments(Unary.Operator) or HasInlineComments(Unary.Operand)
	elseif Kind == "Parentheses" then
		const Parentheses = Node :: Tree.Parentheses

		return ContainsMatch(Parentheses.Open.Trailing, "All")
			or ContainsMatch(Parentheses.Close.Leading, "All")
			or ContainsComments(Parentheses.Inner)
	elseif Kind == "TypeAssertion" then
		return HasInlineComments((Node :: Tree.TypeAssertion).Value)
	end

	return false
end

-- Whether a list should be laid out one item per line because of comments between its items.
const function ListHasInlineComments(List: Tree.List<unknown>, IncludeLeading: boolean): boolean
	for Position, Item in List.Items do
		if Position < #List.Items and #TrailingComments(Item) > 0 then
			return true
		end

		const Separator = List.Separators[Position]

		if
			(Separator and TokenContainsComments(Separator))
			or (IncludeLeading and #LeadingComments(Item) > 0)
			or HasInlineComments(Item)
		then
			return true
		end
	end

	return false
end

-- Node moved onto a new line indented for Shape, keeping the comments that led it, each on its own line.
const function PrependNewLineIndent<T>(Context: Context, Node: T, Shape: Shape): T
	const Result: {Trivia} = {}

	for _, Item in Leading(Node) do
		if IsComment(Item) then
			table.insert(Result, Style.NewLine())
			table.insert(Result, Style.Indent(Context, Shape))
			table.insert(Result, Item)
		end
	end

	table.insert(Result, Style.NewLine())
	table.insert(Result, Style.Indent(Context, Shape))

	return WithLeading(Node, Result)
end

return {
	EdgeToken = EdgeToken,
	WithLeading = WithLeading,
	WithTrailing = WithTrailing,
	AppendLeading = AppendLeading,
	AppendTrailing = AppendTrailing,
	Strip = Strip,
	StripLeading = StripLeading,
	StripTrailing = StripTrailing,
	Leading = Leading,
	Trailing = Trailing,
	IsComment = IsComment,
	IsWhitespace = IsWhitespace,
	IsNewLine = IsNewLine,
	ContainsNewLine = ContainsNewLine,
	Comments = Comments,
	SpacePrefixedComments = SpacePrefixedComments,
	HasLeadingComments = HasLeadingComments,
	HasTrailingComments = HasTrailingComments,
	LeadingComments = LeadingComments,
	TrailingComments = TrailingComments,
	TakeLeadingComments = TakeLeadingComments,
	TakeTrailingTrivia = TakeTrailingTrivia,
	TakeTrailingComments = TakeTrailingComments,
	TokenContainsComments = TokenContainsComments,
	ContainsComments = ContainsComments,
	SpansMultipleLines = SpansMultipleLines,
	HasInlineComments = HasInlineComments,
	ListHasInlineComments = ListHasInlineComments,
	PrependNewLineIndent = PrependNewLineIndent,
}
