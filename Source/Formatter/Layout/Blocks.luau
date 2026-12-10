--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Lays out blocks: each statement on its own line, the blank lines before the first one dropped unless the
        style keeps them, and `;` kept only where dropping it would join the next statement to this one; and the
        `return`, `break` and `continue` that end a block.

    Design Notes:
        Remakes StyLua's block.rs. A dropped `;` leaves its comments at the end of the statement. A `const` keeps
        its `;` as a `local` does and a compound assignment as an assignment does (StyLua drops both).
]]

const Lists = require("./Lists")
const Rules = require("./Rules")
const Space = require("./Space")
const Style = require("./Style")
const Tokens = require("./Tokens")
const Tree = require("@Formatter/Syntax/Tree")
const Trivia = require("./Trivia")

type Context = Style.Context
type Shape = Space.Shape
type Token = Tree.Token
type Expression = Tree.Expression
type List<T> = Tree.List<T>

const function FormatReturn(Context: Context, Node: Tree.Return, Shape: Shape): Tree.Return
	const Values = Node.Values

	if #Values.Items == 0 then
		return {Kind = "Return", Return = Tokens.FormatSymbol(Context, Node.Return, "return", Shape), Values = Values}
	end

	-- 7 = "return "
	const ValuesShape = Space.Add(Shape, 7)
	const TokenHasComments = Trivia.HasTrailingComments(Node.Return, "Single")
	const ContainsComments = TokenHasComments or Trivia.ListHasInlineComments(Values :: List<unknown>, true)
	local FunctionsOrTables = true

	for _, Value in Values.Items do
		if Value.Kind ~= "Table" and Value.Kind ~= "Function" then
			FunctionsOrTables = false

			break
		end
	end

	-- A list of tables or functions stays inline even when they span lines; otherwise the list is measured on one
	-- line at any width.
	local Multiline = ContainsComments
	local SingleLine: List<Expression>? = nil

	if not ContainsComments then
		if FunctionsOrTables then
			SingleLine = Lists.Format(Context, Values, ValuesShape, Rules.Expression)
		else
			const Measured = Lists.Format(Context, Values, Space.WithInfiniteWidth(ValuesShape), Rules.Expression)

			SingleLine = Measured
			Multiline = Space.OverBudget(Space.Add(ValuesShape, #Tree.Print(Trivia.StripTrailing(Measured))))
		end
	end

	const CommentBeforeValues = TokenHasComments or Trivia.HasLeadingComments(Values.Items[1], "Single")
	const Return = if CommentBeforeValues
		then Rules.HangEqualToken(Context, Tokens.FormatSymbol(Context, Node.Return, "return", ValuesShape), ValuesShape, false)
		else Tokens.FormatSymbol(Context, Node.Return, "return ", Shape)

	if not Multiline then
		return {Kind = "Return", Return = Return, Values = SingleLine :: List<Expression>}
	elseif #Values.Items == 1 and not CommentBeforeValues then
		-- The better of hanging the value and laying it out normally.
		const Hanging = Rules.HangList(Context, Values, ValuesShape)
		const HangingShape = Space.TakeFirstLine(ValuesShape, Trivia.Strip(Hanging))
		const Normal = Lists.Format(Context, Values, ValuesShape, Rules.Expression)
		const NormalShape = Space.TakeFirstLine(ValuesShape, Trivia.StripTrailing(Normal))
		const Better = if Space.UsedWidth(HangingShape) < Space.UsedWidth(NormalShape) then Hanging else Normal

		return {Kind = "Return", Return = Return, Values = Better}
	end

	const HangLevel = if FunctionsOrTables then nil else 1
	const Multilined = Lists.FormatMultiline(Context, Values, ValuesShape, Rules.Expression, HangLevel)
	const Items: {Expression} = {}

	for Index, Formatted in Multilined.Items do
		local ItemShape = ValuesShape

		if Index > 1 or CommentBeforeValues then
			ItemShape = if HangLevel
				then Space.AddIndentLevel(Space.Reset(ValuesShape), HangLevel)
				else Space.Reset(ValuesShape)
		end

		local Item = Formatted

		if
			Trivia.HasInlineComments(Item)
			or Space.OverBudget(Space.TakeFirstLine(ItemShape, Trivia.StripLeading(Item)))
		then
			const Hung = Rules.HangExpression(Context, Values.Items[Index], ItemShape, 1)

			Item = if Index == 1 then Hung else Trivia.PrependNewLineIndent(Context, Hung, ItemShape)
		end

		if CommentBeforeValues and Index == 1 then
			-- The comments between `return` and the first value go on their own lines before it.
			const Stripped, Comments = Trivia.TakeLeadingComments(Item)
			const Leading: {Tree.Trivia} = {}

			for _, Comment in Comments do
				table.insert(Leading, Style.Indent(Context, ItemShape))
				table.insert(Leading, Comment)
				table.insert(Leading, Style.NewLine())
			end

			table.insert(Leading, Style.Indent(Context, ItemShape))
			Item = Trivia.WithLeading(Stripped, Leading)
		end

		table.insert(Items, Item)
	end

	return {Kind = "Return", Return = Return, Values = {Kind = "List", Items = Items, Separators = Multilined.Separators}}
end

-- Node without the new lines at the start of its leading trivia.
const function WithoutLeadingNewLines<T>(Node: T): T
	const Leading = Trivia.Leading(Node)
	local First = 1

	while Leading[First] and Trivia.IsNewLine(Leading[First]) do
		First += 1
	end

	return Trivia.WithLeading(Node, table.move(Leading, First, #Leading, 1, {}))
end

-- A statement without the blank lines before it; a `local function` with attributes starts at its first attribute.
const function StatementWithoutLeadingNewLines(Statement: Tree.Statement): Tree.Statement
	if Statement.Kind == "LocalFunction" and #Statement.Attributes > 0 then
		const Attributes = table.clone(Statement.Attributes)
		const Copy = table.clone(Statement)

		Attributes[1] = WithoutLeadingNewLines(Attributes[1])
		Copy.Attributes = Attributes

		return Copy
	end

	return WithoutLeadingNewLines(Statement)
end

const function EndsWithIdentifierOrParentheses(Node: Expression): boolean
	if Node.Kind == "Parentheses" or Node.Kind == "Call" or Node.Kind == "Name" or Node.Kind == "Index" then
		return true
	elseif Node.Kind == "Binary" then
		return EndsWithIdentifierOrParentheses(Node.Right)
	elseif Node.Kind == "Unary" then
		return EndsWithIdentifierOrParentheses(Node.Operand)
	elseif Node.Kind == "IfExpression" then
		return EndsWithIdentifierOrParentheses(Node.ElseValue)
	end

	return false
end

-- Whether Statement ends where a following `(` would continue it.
const function StatementEndsWithIdentifierOrParentheses(Statement: Tree.Statement): boolean
	if Statement.Kind == "Assignment" or Statement.Kind == "Local" then
		const Values = Statement.Values.Items

		return #Values > 0 and EndsWithIdentifierOrParentheses(Values[#Values])
	elseif Statement.Kind == "CompoundAssignment" then
		return EndsWithIdentifierOrParentheses(Statement.Value)
	elseif Statement.Kind == "Repeat" then
		return EndsWithIdentifierOrParentheses(Statement.Condition)
	end

	return Statement.Kind == "Call"
end

const function StartsWithParentheses(Target: Expression): boolean
	return Target.Kind == "Index" and Target.Prefix.Kind == "Parentheses"
end

-- Whether Statement needs a `;` so that Next, starting with `(`, does not continue it.
const function RequiresSemicolon(Statement: Tree.Statement, Next: Tree.Statement?): boolean
	if not Next or not StatementEndsWithIdentifierOrParentheses(Statement) then
		return false
	elseif Next.Kind == "Call" then
		return Next.Prefix.Kind == "Parentheses"
	elseif Next.Kind == "Assignment" then
		return StartsWithParentheses(Next.Targets.Items[1])
	elseif Next.Kind == "CompoundAssignment" then
		return StartsWithParentheses(Next.Target)
	end

	return false
end

-- The trailing trivia of a statement whose `;` is dropped: its own, without the final new line, then the comments
-- around the `;`, then the new line.
const function WithoutSemicolon(Statement: {Tree.Trivia}, Semicolon: Token): {Tree.Trivia}
	const Result = table.move(Statement, 1, #Statement - 1, 1, {})
	const Around = table.clone(Semicolon.Leading)

	table.move(Semicolon.Trailing, 1, #Semicolon.Trailing, #Around + 1, Around)

	const Comments = Trivia.SpacePrefixedComments(Around)

	table.move(Comments, 1, #Comments, #Result + 1, Result)
	table.insert(Result, Style.NewLine())

	return Result
end

function Rules.LastStatementNoTrivia(Context: Context, Node: Tree.LastStatement, Shape: Shape): Tree.LastStatement
	if Node.Kind == "Return" then
		return FormatReturn(Context, Node, Shape)
	elseif Node.Kind == "Break" then
		return {Kind = "Break", Token = Tokens.FormatSymbol(Context, Node.Token, "break", Shape)}
	end

	return {Kind = "Continue", Token = Tokens.FormatSymbol(Context, Node.Token, "continue", Shape)}
end

function Rules.LastStatement(Context: Context, Node: Tree.LastStatement, Shape: Shape): Tree.LastStatement
	if not Style.ShouldFormat(Context, Node) then
		return Node
	end

	const Formatted = Trivia.AppendLeading(Rules.LastStatementNoTrivia(Context, Node, Shape), {Style.Indent(Context, Shape)})

	return Trivia.AppendTrailing(Formatted, {Style.NewLine()})
end

function Rules.Block(Context: Context, Block: Tree.Block, Shape: Shape): Tree.Block
	const Statements: {Tree.Statement} = {}
	const Semicolons: {[number]: Token} = {}
	local Current = Context
	local RemoveLeadingNewLines = not Style.PreserveBlockNewlineGaps(Context)

	for Index, Source in Block.Statements do
		Current = Style.Toggle(Current, Source)

		const StatementShape = Space.Reset(Shape)
		local Statement = Rules.Statement(Current, Source, StatementShape)

		if RemoveLeadingNewLines then
			if Style.ShouldFormat(Current, Statement) then
				Statement = StatementWithoutLeadingNewLines(Statement)
			end

			RemoveLeadingNewLines = false
		end

		const Semicolon = Block.Semicolons[Index]

		if RequiresSemicolon(Statement, Block.Statements[Index + 1]) then
			const Stripped, Moved = Trivia.TakeTrailingTrivia(Statement)
			const Token = if Semicolon
				then Tokens.FormatSymbol(Current, Semicolon, ";", StatementShape)
				else Tokens.Symbol(";")

			Statement = Stripped
			Semicolons[Index] = Trivia.AppendTrailing(Token, Moved)
		elseif Semicolon then
			Statement = Trivia.WithTrailing(Statement, WithoutSemicolon(Trivia.Trailing(Statement), Semicolon))
		end

		table.insert(Statements, Statement)
	end

	local Last: Tree.LastStatement? = nil

	if Block.Last then
		Current = Style.Toggle(Current, Block.Last)

		local Formatted = Rules.LastStatement(Current, Block.Last, Space.Reset(Shape))

		if RemoveLeadingNewLines and Style.ShouldFormat(Current, Formatted) then
			Formatted = WithoutLeadingNewLines(Formatted)
		end

		if Block.LastSemicolon then
			Formatted = Trivia.WithTrailing(Formatted, WithoutSemicolon(Trivia.Trailing(Formatted), Block.LastSemicolon))
		end

		Last = Formatted
	end

	return {Kind = "Block", Statements = Statements, Semicolons = Semicolons, Last = Last}
end

return {}
