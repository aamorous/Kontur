// Every specialization has its own syntax. Keep name and source references
// shared, but detach the lists before visiting any of their children.
enum SyntaxRecord {
    Type,
    Expr,
    Stmt,
    Clause,
    Proc
}

enum SyntaxEdge {
    TypeArgs,
    TypeResults,
    Size,
    LayoutSize,
    Left,
    Right,
    Condition,
    Prefix,
    Arguments,
    Cast,
    Block,
    Statements,
    Declaration,
    Arena,
    Values,
    Targets,
    Expression,
    Then,
    Else,
    Body,
    Iterator,
    Cases,
    Results,
    Matches,
    Branch,
    Select,
    ParameterType,
    Default,
    ReturnTypes,
    ProcedureBody
}

@safe extern fun kc_tree_copy(source, kind: int) -> int

@safe extern fun kc_tree_edge(parent, edge, index, replacement: int) -> int

@safe extern fun kc_tree_position(expression, origin: int)

@safe extern fun kc_tree_arguments(expression: int)

struct SyntaxJob {
    node: int
    kind: SyntaxRecord
}

// A read-only walk follows the same syntax edges as a specialization.
// Only a clone may detach vectors, replace children or rebind arguments.
fun syntax_children(work: *list[SyntaxJob], parent: int, edge: SyntaxEdge, kind: SyntaxRecord, copying: bool) {
    for index in 0..kc_tree_edge(parent, int(edge), -1, 0) {
        child := kc_tree_edge(parent, int(edge), index, 0)
        if child != 0 {
            if copying {
                child = kc_tree_copy(child, int(kind))
                _ = kc_tree_edge(parent, int(edge), index, child)
            }
            work.push(SyntaxJob{node: child, kind: kind})
        }
    }
}

fun syntax_expand(work: *list[SyntaxJob], job: SyntaxJob, copying: bool) {
    node := job.node
    switch job.kind {
    case SyntaxRecord.Type:
        syntax_children(*work, node, SyntaxEdge.TypeArgs, SyntaxRecord.Type, copying)
        syntax_children(*work, node, SyntaxEdge.TypeResults, SyntaxRecord.Type, copying)
        syntax_children(*work, node, SyntaxEdge.Size, SyntaxRecord.Expr, copying)
        syntax_children(*work, node, SyntaxEdge.LayoutSize, SyntaxRecord.Expr, copying)
    case SyntaxRecord.Expr:
        syntax_children(*work, node, SyntaxEdge.Left, SyntaxRecord.Expr, copying)
        syntax_children(*work, node, SyntaxEdge.Right, SyntaxRecord.Expr, copying)
        syntax_children(*work, node, SyntaxEdge.Condition, SyntaxRecord.Expr, copying)
        if copying {
            syntax_children(*work, node, SyntaxEdge.Prefix, SyntaxRecord.Expr, copying)
        }
        syntax_children(*work, node, SyntaxEdge.Arguments, SyntaxRecord.Expr, copying)
        syntax_children(*work, node, SyntaxEdge.Cast, SyntaxRecord.Type, copying)
        syntax_children(*work, node, SyntaxEdge.Block, SyntaxRecord.Stmt, copying)
        if copying && kc_tc_expr(node, 34) != 0 {
            kc_tree_arguments(node)
        }
    case SyntaxRecord.Stmt:
        syntax_children(*work, node, SyntaxEdge.Statements, SyntaxRecord.Stmt, copying)
        syntax_children(*work, node, SyntaxEdge.Declaration, SyntaxRecord.Type, copying)
        syntax_children(*work, node, SyntaxEdge.Arena, SyntaxRecord.Expr, copying)
        syntax_children(*work, node, SyntaxEdge.Values, SyntaxRecord.Expr, copying)
        syntax_children(*work, node, SyntaxEdge.Targets, SyntaxRecord.Expr, copying)
        syntax_children(*work, node, SyntaxEdge.Expression, SyntaxRecord.Expr, copying)
        syntax_children(*work, node, SyntaxEdge.Then, SyntaxRecord.Stmt, copying)
        syntax_children(*work, node, SyntaxEdge.Else, SyntaxRecord.Stmt, copying)
        syntax_children(*work, node, SyntaxEdge.Body, SyntaxRecord.Stmt, copying)
        syntax_children(*work, node, SyntaxEdge.Iterator, SyntaxRecord.Expr, copying)
        syntax_children(*work, node, SyntaxEdge.Cases, SyntaxRecord.Clause, copying)
        syntax_children(*work, node, SyntaxEdge.Results, SyntaxRecord.Expr, copying)
    case SyntaxRecord.Clause:
        syntax_children(*work, node, SyntaxEdge.Matches, SyntaxRecord.Expr, copying)
        syntax_children(*work, node, SyntaxEdge.Branch, SyntaxRecord.Stmt, copying)
        syntax_children(*work, node, SyntaxEdge.Select, SyntaxRecord.Expr, copying)
    case SyntaxRecord.Proc:
        syntax_children(*work, node, SyntaxEdge.ParameterType, SyntaxRecord.Type, copying)
        syntax_children(*work, node, SyntaxEdge.Default, SyntaxRecord.Expr, copying)
        syntax_children(*work, node, SyntaxEdge.ReturnTypes, SyntaxRecord.Type, copying)
        syntax_children(*work, node, SyntaxEdge.ProcedureBody, SyntaxRecord.Stmt, copying)
    }
}

// A long chain of binary expressions must not consume the native call stack.
fun syntax_clone(source: int, kind: SyntaxRecord) -> int {
    if source == 0 {
        return 0
    }
    root := kc_tree_copy(source, int(kind))
    work: list[SyntaxJob] = {{node: root, kind: kind}}
    for work.len != 0 {
        job := work[work.len - 1]
        work.remove(work.len - 1)
        syntax_expand(*work, job, true)
    }
    return root
}

fun syntax_procedure(procedure: int) -> int = syntax_clone(procedure, SyntaxRecord.Proc)

fun syntax_type(node: int) -> int = syntax_clone(node, SyntaxRecord.Type)

fun syntax_default(expression, origin: int, shallow: bool) -> int {
    copy := shallow ? kc_vm_clone_expr(expression) : syntax_clone(expression, SyntaxRecord.Expr)
    kc_tree_position(copy, origin)
    return copy
}
