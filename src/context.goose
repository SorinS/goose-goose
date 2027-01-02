// A process runs one compilation. Its tables are the fields of one global
// owner, so that an id can have the index type of its table: it is checked
// where it is made, and not where it is used. No table an id names shrinks.
root struct Compiler {
    sources: Source[>..] = [],
    text_storage: u8[>..] = [],
    // B3: interned own_text strings, so assembly retries do not fill text_storage.
    // The index doubles when it is half full (model.goose's own_text).
    text_index: i64[>..] = [],
    text_starts: i64[>..] = [],
    text_lens: i64[>..] = [],
    tokens: Token[>..] = [],
    nodes: Node[>..] = [],
    edges: Edge[>..] = [],
    declarations: NodeId[>..] = [],
    imports: Import[>..] = [],
    packages: Package[>..] = [],
    types: Type[>..] = [],
    type_edges: TypeEdge[>..] = [],
    fielddefs: Field[>..] = [],
    scopes: Scope[>..] = [],
    symbols: Symbol[>..] = [],
    global_names: SymbolEnd[>..] = [],
    function_instances: FunctionInstance[>..] = [],
    specializations: Specialization[>..] = [],
    checked_calls: CheckedCall[>..] = [],
    unwinds: Unwind[>..] = [],
    // The specializations whose bodies are being checked, innermost last.
    check_stack: SpecId[>..] = [],
    // What a call's arguments give the parameters (check_function's given_by).
    given: Given[>..] = [],
    spec_table: SpecEnd[>..] = [],
    // Definite assignment's flow (spec 4.4): the tracked locals, the first
    // now.da_tracked of them live; saved states, a stack to now.da_top; the
    // loops and blocks being checked, to now.da_loop_depth; and for each
    // body being checked (ctx.check_stack's depth), where its returns'
    // states join.
    da_tracked: SymbolId[>..] = [],
    da_saved: DaState[>..] = [],
    da_loops: DaLoop[>..] = [],
    da_returns: i64[>..] = [],
    // share_specializations's: the calls of each body, where each body's
    // begin, the classes, a table of them, and the specialization whose C
    // stands for each.
    share_calls: i64[>..<] = [],
    share_first: i64[>..<] = [],
    share_class: i64[>..<] = [],
    share_next: i64[>..<] = [],
    share_table: i64[>..<] = [],
    share_rep: SpecId[>..<] = [],
    shrinks: Shrink[>..] = [],
    held_edges: HeldEdge[>..] = [],
    carried: Carried[>..] = [],
    embeds: Embed[>..] = [],
    // The packages' sidecars' entries, the program's first (boundary.goose).
    natives: NativeEntry[>..] = [],
    live_views: LiveView[>..] = [],
    global_order: NodeId[>..] = [],
    c_output: u8[>..] = [],
    c_declarations: u8[>..] = [],
    c_final: u8[>..] = [],
    c_controls: Control[>..<] = [],
    c_arguments: (const u8[:])[>..<] = [],
    ir_values: IrValue[>..<] = [],
    ir_names: IrName[>..<] = [],
    ir_terms: IrTerm[>..<] = [],
    asm_text: u8[>..] = [],
    asm_bits: RegisterBits[>..] = [],
    ir_blocks: IrBlock[>..<] = [],
    ir_vars: IrVariable[>..<] = [],
    flow_names: FlowName[>..<] = [],
    flow_controls: FlowControl[>..<] = [],
    flow_assigned: SymbolId[>..<] = [],
    flow_moves: FlowMove[>..<] = [],
    flow_order: BlockId[>..<] = [],
    flow_hoists: FlowHoist[>..<] = [],
    flow_variant: SymbolId[>..<] = [],
    flow_arm: FlowArm[>..<] = [],
    flow_callees: SpecId[>..<] = [],
    flow_carries: FlowCarry[>..<] = [],
    flow_call_args: ValueId[>..<] = [],
    reach_calls: SpecId[>..<] = [],
    reach_work: SpecId[>..<] = [],
    reach_seen: bool[>..<] = [],
    flow_fields: FlowField[>..<] = [],
    flow_struct_values: ValueId[>..<] = [],
    mem_ops: ValueId[>..<] = [],
    asm_buffer_m: (const u8[:])[>..<] = [],
    asm_buffer_o: (const u8[:])[>..<] = [],
    flow_inlines: FlowInline[>..<] = [],
    spec_sites: i64[>..<] = [],
    spec_est: i64[>..<] = [],
    spec_recursive: i64[>..<] = [],
    spec_shape: i64[>..<] = [],
    spec_straight: i64[>..<] = [],
    flow_memory_syms: SymbolId[>..<] = [],
    flow_call_slots: i64[>..<] = [],
    asm_candidates: AsmCandidate[>..<] = [],
    asm_callees: SpecId[>..<] = [],
    slot_held: i64[>..<] = [],
    // B2.5: the constant each register is known to hold (reg_known), in a
    // block of a function with control flow.
    reg_value: u64[>..<] = [],
    reg_known: bool[>..<] = [],
    asm_buffer_p: i64[>..<] = [],
    // B2.5: statements run in C for assembly (flow.goose's islands), the
    // locals each reads, and those of the function being lowered and of
    // each candidate.
    islands: Island[>..<] = [],
    island_reads: SymbolId[>..<] = [],
    flow_islands: i64[>..<] = [],
    asm_islands: i64[>..<] = [],
    // B2.5: each block's own place of each variable at its entry
    // (flow.goose's loc_in; empty where every variable keeps its own), and
    // the blocks' counts of predecessors.
    flow_loc: i64[>..<] = [],
    // B2.6: the outermost loops of the function being lowered, the 64-bit
    // constants hoisted before them (flow.goose's FlowLoop and FlowWide),
    // and the constants a loop's optimized blocks load, while they are
    // counted (flow_wide_scan).
    flow_loops: FlowLoop[>..<] = [],
    flow_wides: FlowWide[>..<] = [],
    wide_reads: WideRead[>..<] = [],
    // B2.6: a block's spill slots (x86.goose's spill_register): whether each
    // holds a register's value now, and what was known of that register.
    spill_taken: bool[>..<] = [],
    spill_bits: RegisterBits[>..<] = [],
    // B2.6: the machine model's state for the block being measured
    // (x86.goose's model_insn): the instruction that wrote each register
    // last, and the block's instructions.
    model_ready: i64[>..<] = [],
    model_insns: ModelInsn[>..<] = [],
    // F5: goose's names of the types at the extern boundary, the C of their
    // typedefs and the types it has defined (boundary.goose).
    goose_names: (const u8[:])[>..<] = [],
    goose_types: u8[>..] = [],
    // The types of the extern fns no call reaches (boundary.goose).
    goose_unused: TypeId[>..<] = [],
    // Whether each specialization is of an extern crossing goose's boundary
    // (prepare_boundary), and the externs' C names known to be the
    // runtime's or not.
    goose_crossing: bool[>..<] = [],
    goose_runtime_names: (const u8[:])[>..<] = [],
    goose_runtime_known: bool[>..<] = [],
    // B3: each symbol's byte offset in the C's gg_globals, -1 for one that is
    // no global variable or comes after one of a layout the backend does not
    // know (memory.goose's global_layout).
    global_offsets: i64[>..<] = [],
    // B3: the bytes of the string literals assembly names, in gg_asm_lits.
    asm_lit_bytes: u8[>..] = [],
}
var ctx = Compiler {};

type SourceId = u32 in ctx.sources;
type TokenId = u32 in ctx.tokens;
type NodeId = u32 in ctx.nodes;
type EdgeId = u32 in ctx.edges;
type TypeId = u32 in ctx.types;
type FieldId = u32 in ctx.fielddefs;
type ScopeId = u32 in ctx.scopes;
type SymbolId = u32 in ctx.symbols;
type SpecId = u32 in ctx.specializations;
// B3: a plain index, so that the IR tables can shrink after each function
// (goose does not shrink a table an id names).
type ValueId = u32;
type PackageId = u32 in ctx.packages;
type EmbedId = u32 in ctx.embeds;

// An id that may be absent. No value of an index type can say so, as each
// is an element's, and an element cannot hold an id of its own table before
// the table has one. `past` is one past the element, and 0 for none: where
// it is a local known to be above 0, `past - 1` indexes without a check.
// The struct keeps an id from converting to a `past`, which would take
// element n for element n - 1. An optional index type (`u32 in? ctx.nodes`)
// is this without the struct, but this compiler does not compile one.
type TokenEnd = u32 upto ctx.tokens;
type NodeEnd = u32 upto ctx.nodes;
type EdgeEnd = u32 upto ctx.edges;
type TypeEnd = u32 upto ctx.types;
type TypeEdgeEnd = u32 upto ctx.type_edges;
type FieldEnd = u32 upto ctx.fielddefs;
type ScopeEnd = u32 upto ctx.scopes;
type SymbolEnd = u32 upto ctx.symbols;
type SpecEnd = u32 upto ctx.specializations;
type ShrinkEnd = u32 upto ctx.shrinks;
type ValueEnd = u32;
type UnwindEnd = u32 upto ctx.unwinds;
type CallEnd = u32 upto ctx.checked_calls;
struct MaybeToken { past: TokenEnd = 0 as TokenEnd }
struct MaybeNode { past: NodeEnd = 0 as NodeEnd }
struct MaybeEdge { past: EdgeEnd = 0 as EdgeEnd }
struct MaybeType { past: TypeEnd = 0 as TypeEnd }
struct MaybeTypeEdge { past: TypeEdgeEnd = 0 as TypeEdgeEnd }
struct MaybeField { past: FieldEnd = 0 as FieldEnd }
struct MaybeScope { past: ScopeEnd = 0 as ScopeEnd }
struct MaybeSymbol { past: SymbolEnd = 0 as SymbolEnd }
struct MaybeSpec { past: SpecEnd = 0 as SpecEnd }
struct MaybeShrink { past: ShrinkEnd = 0 as ShrinkEnd }
struct MaybeValue { past: ValueEnd = 0 as ValueEnd }

fn some_token(id: TokenId) -> MaybeToken { return MaybeToken { (id + 1) as TokenEnd }; }
fn some_node(id: NodeId) -> MaybeNode { return MaybeNode { (id + 1) as NodeEnd }; }
fn some_type(id: TypeId) -> MaybeType { return MaybeType { (id + 1) as TypeEnd }; }
fn some_scope(id: ScopeId) -> MaybeScope { return MaybeScope { (id + 1) as ScopeEnd }; }
fn some_symbol(id: SymbolId) -> MaybeSymbol { return MaybeSymbol { (id + 1) as SymbolEnd }; }
fn some_spec(id: SpecId) -> MaybeSpec { return MaybeSpec { (id + 1) as SpecEnd }; }
fn some_value(id: ValueId) -> MaybeValue { return MaybeValue { (id + 1) as ValueEnd }; }

// The id that is known to be there, for the kind of node or the pass it is
// read in. These are checked: none is 0, and 0 - 1 is no index.
fn the_token(m: MaybeToken) -> TokenId { return (m.past - 1) as TokenId; }
fn the_node(m: MaybeNode) -> NodeId { return (m.past - 1) as NodeId; }
fn the_edge(m: MaybeEdge) -> EdgeId { return (m.past - 1) as EdgeId; }
fn the_type(m: MaybeType) -> TypeId { return (m.past - 1) as TypeId; }
fn the_field(m: MaybeField) -> FieldId { return (m.past - 1) as FieldId; }
fn the_scope(m: MaybeScope) -> ScopeId { return (m.past - 1) as ScopeId; }
fn the_symbol(m: MaybeSymbol) -> SymbolId { return (m.past - 1) as SymbolId; }
fn the_spec(m: MaybeSpec) -> SpecId { return (m.past - 1) as SpecId; }
fn the_value(m: MaybeValue) -> ValueId { return (m.past - 1) as ValueId; }

struct CValue {
    code: const u8[:],
    ty: TypeId,
    address: const u8[:] = "",
    stack: const u8[:] = "",
    slot: i64 = -1,
}
struct Control { again: i64, done: i64 }
struct FunctionInstance { template: SymbolId, arguments: MaybeTypeEdge, symbol: SymbolId }

// Where the passes are. These are apart from the tables because an id's
// type is only of use once its table is there.
struct Progress {
    current_namespace: MaybeToken = MaybeToken {},
    cursor: u32 = 0,
    parse_limit: TokenEnd = 0 as TokenEnd,
    parse_depth: i64 = 0,
    // The expression the parser reads next is an operator's operand.
    parse_operand: bool = false,
    effect_revision: i64 = 0,
    visit: i64 = 0,
    checking_function: MaybeSpec = MaybeSpec {},
    loop_depth: i64 = 0,
    // A break was checked in the innermost loop or block being checked.
    break_seen: bool = false,
    // The statement being checked, counted over the whole program.
    statement: i64 = 0,
    // The symbols before the innermost loop being checked, and a count of
    // the changes to what one of them holds or views (check_loop).
    loop_mark: i64 = 0,
    held_revision: i64 = 0,
    // A count of all changes to what a variable holds or views.
    view_revision: i64 = 0,
    // The for loops being checked, the first of ctx.live_views: a stack that
    // never shrinks, so that no table of ctx does while the checker runs.
    live_count: i64 = 0,
    // The bodies being checked, the first of ctx.check_stack.
    check_depth: i64 = 0,
    // Definite assignment's (ctx.da_tracked): no path reaches where the
    // checker is; a whole local is being assigned, not read.
    da_tracked: i64 = 0,
    da_top: i64 = 0,
    da_loop_depth: i64 = 0,
    da_unreached: bool = false,
    da_assigning: bool = false,
    // A count of the changes to a tracked local's state.
    da_revision: i64 = 0,
    // The entries of ctx.spec_table.
    spec_table_count: i64 = 0,
    // The root struct's field a constructed array is appended to
    // (check_appended_construction).
    construct_field: MaybeField = MaybeField {},
    // The nodes the const for expansion being checked has made, its nested
    // ones' included, and how deep they nest (expand_const_for).
    const_for_nodes: i64 = 0,
    const_for_depth: i64 = 0,
    c_temporary: i64 = 0,
    c_function: MaybeSpec = MaybeSpec {},
    c_result: i64 = 0,
    c_slots: i64 = 0,
    c_global_slots: i64 = 0,
    c_label: i64 = 0,
    lower_names: i64 = 0,
    opt_first: i64 = 0,
    asm_first: i64 = 0,
    asm_scratch: i64 = 0,
    asm_cl: bool = false,
    asm_cl_value: i64 = -1,
    asm_cl_mask: i64 = 0,
    asm_dry: bool = false,
    asm_count: i64 = 0,
    asm_hint_rule: i64 = 0,
    asm_extend_once: bool = false,
    asm_hoist: bool = false,
    asm_hoist_register: i64 = -1,
    asm_hoist_until: MaybeValue = MaybeValue {},
    asm_failed: bool = false,
    flow_blocks: BlockEnd = 0 as BlockEnd,
    flow_vars: VarEnd = 0 as VarEnd,
    flow_names: i64 = 0,
    flow_controls: i64 = 0,
    flow_assigned: i64 = 0,
    flow_block: i64 = -1,
    flow_failed: bool = false,
    flow_result_bits: i64 = 0,
    flow_result_signed: bool = false,
    flow_result_boolean: bool = false,
    flow_result_void: bool = false,
    flow_mode: bool = false,
    flow_used: i64 = 0,
    flow_pushed: i64 = 0,
    flow_order: OrderEnd = 0 as OrderEnd,
    flags_live: bool = false,
    flow_measure: bool = false,
    flow_all: bool = false,
    flow_falls: bool = false,
    flags_from: i64 = -1,
    flags_code: const u8[:] = "",
    flags_logic: i64 = -1,
    flags_width: i64 = 0,
    flags_key: const u8[:] = "",
    flow_setcc: i64 = 0,
    flow_branches: i64 = 0,
    flow_cmovs: i64 = 0,
    flow_base_var: i64 = -1,
    flow_params: i64 = 0,
    flow_calls: i64 = 0,
    flow_divides: bool = false,
    flow_helpers: i64 = 0,
    flow_max_args: i64 = 0,
    flow_slots: i64 = 0,
    asm_helpers: i64 = 0,
    flow_frame: i64 = 0,
    flow_out: i64 = 0,
    flow_panics: i64 = 0,
    flow_div_branches: i64 = 0,
    flow_split: bool = false,
    flow_split_assignments: bool = false,
    flow_pressure: bool = false,
    flow_budget: i64 = 14,
    opt_apart: bool = false,
    asm_last: i64 = 0,
    asm_pair_value: i64 = -1,
    asm_pair_register: i64 = -1,
    asm_eliminable: bool = false,
    asm_inplace: i64 = 0,
    asm_tested: i64 = -1,
    uop_memory_rex: bool = false,
    uop_offset: i64 = 0,
    uop_fuses: bool = false,
    uop_ways: i64 = 0,
    uop_window0: i64 = -1,
    uop_used0: i64 = 0,
    uop_room0: i64 = 0,
    uop_window16: i64 = -1,
    uop_used16: i64 = 0,
    uop_room16: i64 = 0,
    mem_seq: i64 = 0,
    mem_result_store: bool = false,
    uop_cold: bool = false,
    asm_epilogue: bool = false,
    asm_products: i64 = 0,
    asm_buffering: bool = false,
    insn_reads: i64 = 0,
    insn_writes: i64 = 0,
    flow_panic_kinds: i64 = 0,
    mem_epoch: i64 = 0,
    // B3, --all: the frame a MEMORY-class struct call last wrote.
    mem_struct_area: i64 = -1,
    flow_memory: bool = false,
    flow_fields: i64 = 0,
    flow_result_struct: MaybeType = MaybeType {},
    flow_result_hidden: i64 = -1,
    flow_base_slot: i64 = 0,
    flow_stack_args: bool = false,
    uop_total: i64 = 0,
    uop_jcc: i64 = 0,
    uop_last: i64 = 0,
    flow_spec: MaybeSpec = MaybeSpec {},
    flow_area: i64 = 0,
    flow_sroa_retry: bool = false,
    // B3, --all: lowering hit FLOW_VARIABLES; the function is lowered again
    // calling callees that branch, instead of inlining them.
    flow_varlimit: bool = false,
    flow_call_branchy: bool = false,
    // B3, --all: a capturing nested function's parent pointer, and the
    // parent's capture frame of the locals those nested functions read.
    flow_parent_var: i64 = -1,
    flow_capture_frame: i64 = -1,
    asm_leaves: bool = false,
    flow_trace: bool = false,
    flow_why: const u8[:] = "",
    flow_depth: i64 = 0,
    flow_new: bool = false,
    flow_split_inline: bool = false,
    opt_share_loads: bool = false,
    flow_tail_block: i64 = -1,
    flow_rbp: bool = false,
    flags_arith: i64 = -1,
    flags_arith_width: i64 = 0,
    flow_rodata: bool = false,
    // B3: the function being lowered reads or writes a global variable, in
    // the C's gg_globals (memory.goose's mem_global).
    flow_globals: bool = false,
    // B3, --all: the function names a string literal in gg_asm_lits, and
    // how many data-stack slots its local resizable arrays take.
    flow_lits: bool = false,
    flow_data_slots: i64 = 0,
    flow_result_slice: bool = false,
    // B3, --all: a stacked result, written through the hidden gg_reference.
    flow_result_stacked: bool = false,
    flow_result_header: i64 = -1,
    flow_result_stack: i64 = -1,
    // B3, --all: the length variable of the last inlined slice result.
    flow_inline_len: i64 = -1,
    flow_each_data: i64 = -1,
    flow_each_len: i64 = -1,
    flow_unrolled: bool = false,
    flow_narrow_inline: bool = false,
    // `--lines`: %line before each run of instructions from one Goose line.
    asm_lines: bool = false,
    ir_pos: i64 = 0,
    asm_pos: i64 = 0,
    asm_pos_written: i64 = -1,
    // `--line-prefix=OLD=NEW`: OLD at the start of a %line's file made NEW.
    asm_line_old: const u8[:] = "",
    asm_line_new: const u8[:] = "",
    // B2.5: the conditional jumps of counted loops' own tests, and whether
    // the one being written is one.
    flow_loop_tests: i64 = 0,
    asm_loop_test: bool = false,
    // B2.5: the block being optimized, scheduled or assembled (-1 for none),
    // and flow_residency turned off for a function lowered again.
    cur_block: i64 = -1,
    flow_no_residency: bool = false,
    flow_resident_failed: bool = false,
    // B2.5: the measuring run's count of the loops' instructions and of those
    // that touch a stack slot.
    flow_counting: bool = false,
    loop_insns: i64 = 0,
    loop_slot_insns: i64 = 0,
    // Development switches (--x=N, a sum of these bits), off by default:
    // 1 the source's order only where no other variant fits (B2.4's way), 2
    // no soft conflicts in the coloring (flow_color's def_at), 4 a dump of
    // each function's blocks and registers on stderr (flow_dump), 128 no
    // per-block places of a crowded loop's variables (flow_residency), 256
    // the cost of each lowering of a function whose block did not fit, on
    // stderr (B2.6's flow_assemble_tries), 1024 no short loop unrolled
    // (flow_unroll_factor), 2048 the loop rule's size condition lifted (for
    // timing the loops it keeps), 4096 no list schedule (order 6).
    asm_x: i64 = 0,
    // B2.6: spills inside a block (x86.goose's spill_victim) allowed, and
    // not now (a block's end); the most spill slots a block of the chosen
    // code takes; and the chosen code's cost, its instructions weighted by
    // their loops' depth (flow_assemble_tries compares two lowerings).
    asm_spill: bool = false,
    asm_no_evict: bool = false,
    flow_spills: i64 = 0,
    flow_cost: i64 = 0,
    // B2.6: the machine model on (a loop block's dry runs, flow_choose), its
    // estimate of the block, and the instruction that wrote the flags last.
    model_on: bool = false,
    model_end: i64 = 0,
    model_flags: i64 = -1,
    // B3: a dry-run schedule reuses one block's scheduled values (lower.goose's
    // ir_value): the block, where they start, and the next slot to write.
    sched_on: bool = false,
    sched_block: i64 = -1,
    sched_base: i64 = -1,
    sched_at: i64 = 0,
    // F5: `--native FILE`, where the native parts the program needs are
    // written; the C file's path, which c_headers are written relative to;
    // and whether the program's C crosses goose's extern boundary.
    native_plan: const u8[:] = "",
    c_path: const u8[:] = "",
    boundary: bool = false,
}
var now = Progress {};
