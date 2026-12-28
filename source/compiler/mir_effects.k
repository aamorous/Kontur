    // Memory CSE uses target-neutral effects and SSA operands. A write through
    // any place is a barrier: different parameters can alias.
    const MEMORY_READ = 1
    const MEMORY_WRITE = 2
    const MEMORY_PANIC = 4
    const MEMORY_CALL = 8
    const MEMORY_LIFETIME = 16
    const MEMORY_SCHEDULE = 32

    // Shared by the optimizer, the verifier and diagnostic output.
    // Deliberately exhaustive. An added instruction needs an effect class.
    fun mir_op_effects(op: SsaOp) -> int = switch op {
    case SsaOp.Bad, SsaOp.Integer, SsaOp.Boolean, SsaOp.Read, SsaOp.Copy, SsaOp.Add, SsaOp.Sub, SsaOp.Mul,
        SsaOp.Neg, SsaOp.Bit_And, SsaOp.Bit_Or, SsaOp.Bit_Xor, SsaOp.Bit_Not, SsaOp.Not, SsaOp.Eq,
        SsaOp.Ne, SsaOp.Lt, SsaOp.Le, SsaOp.Gt, SsaOp.Ge, SsaOp.And, SsaOp.Or, SsaOp.Choose,
        SsaOp.Block, SsaOp.Declare, SsaOp.If, SsaOp.While, SsaOp.Return, SsaOp.Param, SsaOp.Phi,
        SsaOp.Jump, SsaOp.Branch, SsaOp.Discard, SsaOp.For_Range, SsaOp.Break, SsaOp.Continue,
        SsaOp.Unreachable, SsaOp.Switch, SsaOp.Case, SsaOp.Pattern, SsaOp.Shl, SsaOp.Shr, SsaOp.Defer,
        SsaOp.Some, SsaOp.None, SsaOp.Ok, SsaOp.Fail, SsaOp.Tag, SsaOp.Payload, SsaOp.Error,
        SsaOp.Coalesce, SsaOp.Propagate, SsaOp.If_Present, SsaOp.Result_Switch, SsaOp.Errdefer,
        SsaOp.Argument, SsaOp.Float_Bits, SsaOp.Float_Div, SsaOp.Text_Literal, SsaOp.Convert,
        SsaOp.Packet_Zero, SsaOp.Broadcast, SsaOp.Lane_Get, SsaOp.Lane_Put, SsaOp.Packet_Sqrt,
        SsaOp.Packet_Min, SsaOp.Packet_Max, SsaOp.Packet_Clamp, SsaOp.Packet_Select, SsaOp.Packet_All,
        SsaOp.Packet_Any, SsaOp.Lane_Read_Proven, SsaOp.Lane_Write_Proven, SsaOp.Float_Sqrt,
        SsaOp.Record_Zero, SsaOp.Field_Get, SsaOp.Field_Put, SsaOp.Field_Address,
        SsaOp.Text_View_Empty, SsaOp.Record_Borrow, SsaOp.Procedure_Address, SsaOp.Op_Count:
        0
    case SsaOp.Text_Empty, SsaOp.Text_Static, SsaOp.Give_Init, SsaOp.Map_Empty, SsaOp.List_Empty,
        SsaOp.Record_Local, SsaOp.End_Lifetime, SsaOp.Channel_Empty:
        MEMORY_LIFETIME
    case SsaOp.Text_Clear, SsaOp.List_Clear, SsaOp.Write_Ref, SsaOp.Store:
        MEMORY_WRITE
    case SsaOp.Text_Push:
        MEMORY_READ | MEMORY_WRITE | MEMORY_PANIC
    case SsaOp.Text_Reserve, SsaOp.List_Push, SsaOp.List_Reserve, SsaOp.List_Hint, SsaOp.Store_Checked,
        SsaOp.Field_List_Store:
        MEMORY_WRITE | MEMORY_PANIC
    case SsaOp.Borrow_Text, SsaOp.Read_Text_View, SsaOp.Map_Get, SsaOp.Map_Has, SsaOp.Map_Length,
        SsaOp.Length, SsaOp.Field_List_Length, SsaOp.Field_Text_Length, SsaOp.Read_Ref, SsaOp.Load,
        SsaOp.Element_Address:
        MEMORY_READ
    case SsaOp.Give_Poll:
        MEMORY_READ | MEMORY_WRITE | MEMORY_SCHEDULE
    case SsaOp.Write, SsaOp.Field_List_Replace, SsaOp.Field_Text_Replace, SsaOp.Record_Replace,
        SsaOp.Record_Take, SsaOp.Tagged_Make, SsaOp.Tagged_Take, SsaOp.Tagged_Move, SsaOp.Move,
        SsaOp.Drop, SsaOp.Map_Clear:
        MEMORY_WRITE | MEMORY_LIFETIME
    case SsaOp.Clone:
        MEMORY_READ | MEMORY_PANIC | MEMORY_LIFETIME
    case SsaOp.List_Make:
        MEMORY_PANIC | MEMORY_LIFETIME
    case SsaOp.Map_Slot, SsaOp.Map_Default, SsaOp.Map_Set, SsaOp.Map_Reserve, SsaOp.Map_Remove:
        MEMORY_WRITE | MEMORY_READ | MEMORY_PANIC
    case SsaOp.Map_Read, SsaOp.Element_Address_Checked, SsaOp.Field_List_Load, SsaOp.Load_Checked:
        MEMORY_READ | MEMORY_PANIC
    case SsaOp.Lane_Load, SsaOp.Lane_Store, SsaOp.Packet_Shuffle, SsaOp.Packet_Abs, SsaOp.Convert_Checked,
        SsaOp.Checked_Add, SsaOp.Checked_Sub, SsaOp.Checked_Mul, SsaOp.Checked_Neg, SsaOp.Div,
        SsaOp.Div_Checked, SsaOp.Rem, SsaOp.Shl_Checked, SsaOp.Shr_Checked, SsaOp.Procedure_Check:
        MEMORY_PANIC
    case SsaOp.Call:
        MEMORY_READ | MEMORY_WRITE | MEMORY_PANIC | MEMORY_CALL
    case SsaOp.Call_Indirect, SsaOp.Channel_Try_Receive, SsaOp.Channel_Close, SsaOp.Channel_Receive,
        SsaOp.Channel_Send, SsaOp.Task_Wait:
        MEMORY_READ | MEMORY_WRITE | MEMORY_PANIC | MEMORY_CALL | MEMORY_SCHEDULE
    case SsaOp.Channel_New:
        MEMORY_WRITE | MEMORY_PANIC | MEMORY_CALL | MEMORY_LIFETIME
    case SsaOp.Channel_Clone:
        MEMORY_READ | MEMORY_WRITE | MEMORY_CALL | MEMORY_LIFETIME
    case SsaOp.Channel_Take:
        MEMORY_READ | MEMORY_WRITE | MEMORY_LIFETIME
    case SsaOp.Task_Start:
        MEMORY_WRITE | MEMORY_PANIC | MEMORY_CALL | MEMORY_LIFETIME | MEMORY_SCHEDULE
    case SsaOp.Task_Ready:
        MEMORY_READ | MEMORY_CALL | MEMORY_SCHEDULE
    }

    fun mir_op_label(op: SsaOp) -> string = switch op {
    case SsaOp.Bad:
        "invalid"
    case SsaOp.Integer:
        "int"
    case SsaOp.Boolean:
        "bool"
    case SsaOp.Read:
        "load"
    case SsaOp.Copy:
        "copy"
    case SsaOp.Add:
        "add.wrap"
    case SsaOp.Sub:
        "sub.wrap"
    case SsaOp.Mul:
        "mul.wrap"
    case SsaOp.Neg:
        "neg.wrap"
    case SsaOp.Checked_Add:
        "add.checked"
    case SsaOp.Checked_Sub:
        "sub.checked"
    case SsaOp.Checked_Mul:
        "mul.checked"
    case SsaOp.Checked_Neg:
        "neg.checked"
    case SsaOp.Bit_And:
        "bit.and"
    case SsaOp.Bit_Or:
        "bit.or"
    case SsaOp.Bit_Xor:
        "bit.xor"
    case SsaOp.Bit_Not:
        "bit.not"
    case SsaOp.Not:
        "not"
    case SsaOp.Eq:
        "eq"
    case SsaOp.Ne:
        "ne"
    case SsaOp.Lt:
        "lt"
    case SsaOp.Le:
        "le"
    case SsaOp.Gt:
        "gt"
    case SsaOp.Ge:
        "ge"
    case SsaOp.And:
        "and.lazy"
    case SsaOp.Or:
        "or.lazy"
    case SsaOp.Choose:
        "choose"
    case SsaOp.Block:
        "block"
    case SsaOp.Declare:
        "local"
    case SsaOp.Write:
        "store"
    case SsaOp.If:
        "if"
    case SsaOp.While:
        "while"
    case SsaOp.Return:
        "return"
    case SsaOp.Param:
        "param"
    case SsaOp.Phi:
        "phi"
    case SsaOp.Jump:
        "jump"
    case SsaOp.Branch:
        "branch"
    case SsaOp.Length:
        "length"
    case SsaOp.Load:
        "load.index"
    case SsaOp.Load_Checked:
        "load.index.checked"
    case SsaOp.Call:
        "call"
    case SsaOp.Discard:
        "discard"
    case SsaOp.For_Range:
        "for.range"
    case SsaOp.Break:
        "break"
    case SsaOp.Continue:
        "continue"
    case SsaOp.Unreachable:
        "unreachable"
    case SsaOp.Switch:
        "switch"
    case SsaOp.Case:
        "case"
    case SsaOp.Pattern:
        "pattern"
    case SsaOp.Read_Ref:
        "read.ref"
    case SsaOp.Write_Ref:
        "write.ref"
    case SsaOp.Store:
        "store.index"
    case SsaOp.Store_Checked:
        "store.index.checked"
    case SsaOp.Div:
        "div.wrap"
    case SsaOp.Div_Checked:
        "div.checked"
    case SsaOp.Rem:
        "rem"
    case SsaOp.Shl:
        "shl.wrap"
    case SsaOp.Shr:
        "shr.wrap"
    case SsaOp.Shl_Checked:
        "shl.checked"
    case SsaOp.Shr_Checked:
        "shr.checked"
    case SsaOp.Defer:
        "defer"
    case SsaOp.List_Empty:
        "list.empty"
    case SsaOp.List_Make:
        "list.make"
    case SsaOp.List_Push:
        "list.push"
    case SsaOp.List_Clear:
        "list.clear"
    case SsaOp.List_Reserve:
        "list.reserve"
    case SsaOp.Move:
        "move"
    case SsaOp.Clone:
        "clone"
    case SsaOp.Drop:
        "drop"
    case SsaOp.End_Lifetime:
        "lifetime.end"
    case SsaOp.Some:
        "option.some"
    case SsaOp.None:
        "option.none"
    case SsaOp.Ok:
        "result.ok"
    case SsaOp.Fail:
        "result.fail"
    case SsaOp.Tag:
        "tag"
    case SsaOp.Payload:
        "payload"
    case SsaOp.Error:
        "error"
    case SsaOp.Coalesce:
        "or.lazy"
    case SsaOp.Propagate:
        "propagate"
    case SsaOp.If_Present:
        "if.present"
    case SsaOp.Result_Switch:
        "switch.result"
    case SsaOp.Errdefer:
        "errdefer"
    case SsaOp.Argument:
        "argument"
    case SsaOp.Give_Init:
        "schedule.init"
    case SsaOp.Give_Poll:
        "schedule.poll"
    case SsaOp.List_Hint:
        "list.reserve.hint"
    case SsaOp.Float_Bits:
        "float.bits"
    case SsaOp.Float_Div:
        "float.div"
    case SsaOp.Text_Literal:
        "text.literal"
    case SsaOp.Text_Empty:
        "text.empty"
    case SsaOp.Text_Static:
        "text.static"
    case SsaOp.Text_Push:
        "text.push"
    case SsaOp.Text_Clear:
        "text.clear"
    case SsaOp.Text_Reserve:
        "text.reserve"
    case SsaOp.Borrow_Text:
        "borrow.text"
    case SsaOp.Read_Text_View:
        "read.text.view"
    case SsaOp.Convert:
        "convert"
    case SsaOp.Convert_Checked:
        "convert.checked"
    case SsaOp.Packet_Zero:
        "packet.zero"
    case SsaOp.Broadcast:
        "broadcast"
    case SsaOp.Lane_Get:
        "lane.get"
    case SsaOp.Lane_Put:
        "lane.put"
    case SsaOp.Lane_Load:
        "lane.load"
    case SsaOp.Lane_Store:
        "lane.store"
    case SsaOp.Packet_Sqrt:
        "packet.sqrt"
    case SsaOp.Packet_Min:
        "packet.min"
    case SsaOp.Packet_Max:
        "packet.max"
    case SsaOp.Packet_Abs:
        "packet.abs"
    case SsaOp.Packet_Clamp:
        "packet.clamp"
    case SsaOp.Packet_Select:
        "packet.select"
    case SsaOp.Packet_All:
        "packet.all"
    case SsaOp.Packet_Any:
        "packet.any"
    case SsaOp.Packet_Shuffle:
        "packet.shuffle"
    case SsaOp.Lane_Read_Proven:
        "lane.read.proven"
    case SsaOp.Lane_Write_Proven:
        "lane.write.proven"
    case SsaOp.Float_Sqrt:
        "float.sqrt"
    case SsaOp.Record_Zero:
        "record.zero"
    case SsaOp.Field_Get:
        "field.get"
    case SsaOp.Field_Put:
        "field.put"
    case SsaOp.Field_Address:
        "field.address"
    case SsaOp.Element_Address_Checked:
        "element.address.checked"
    case SsaOp.Element_Address:
        "element.address"
    case SsaOp.Map_Empty:
        "map.empty"
    case SsaOp.Map_Read:
        "map.read"
    case SsaOp.Map_Get:
        "map.get"
    case SsaOp.Map_Has:
        "map.has"
    case SsaOp.Map_Set:
        "map.set"
    case SsaOp.Map_Clear:
        "map.clear"
    case SsaOp.Map_Reserve:
        "map.reserve"
    case SsaOp.Map_Remove:
        "map.remove"
    case SsaOp.Map_Length:
        "map.length"
    case SsaOp.Map_Default:
        "map.default"
    case SsaOp.Map_Slot:
        "map.slot"
    case SsaOp.Text_View_Empty:
        "text.view.empty"
    case SsaOp.Field_List_Length:
        "field.list.length"
    case SsaOp.Field_List_Load:
        "field.list.load.checked"
    case SsaOp.Field_List_Store:
        "field.list.store.checked"
    case SsaOp.Field_List_Replace:
        "field.list.replace"
    case SsaOp.Record_Local:
        "record.local"
    case SsaOp.Record_Replace:
        "record.replace"
    case SsaOp.Record_Take:
        "record.take"
    case SsaOp.Record_Borrow:
        "record.borrow"
    case SsaOp.Field_Text_Length:
        "field.text.length"
    case SsaOp.Field_Text_Replace:
        "field.text.replace"
    case SsaOp.Tagged_Make:
        "tagged.make"
    case SsaOp.Tagged_Take:
        "tagged.take"
    case SsaOp.Tagged_Move:
        "tagged.move"
    case SsaOp.Procedure_Check:
        "procedure.check"
    case SsaOp.Call_Indirect:
        "call.indirect"
    case SsaOp.Procedure_Address:
        "procedure.address"
    case SsaOp.Channel_Try_Receive:
        "channel.try_receive"
    case SsaOp.Channel_Close:
        "channel.close"
    case SsaOp.Channel_Receive:
        "channel.receive"
    case SsaOp.Channel_Send:
        "channel.send"
    case SsaOp.Task_Start:
        "task.start"
    case SsaOp.Task_Wait:
        "task.wait"
    case SsaOp.Task_Ready:
        "task.ready"
    case SsaOp.Channel_Empty:
        "channel.empty"
    case SsaOp.Channel_New:
        "channel.new"
    case SsaOp.Channel_Clone:
        "channel.clone"
    case SsaOp.Channel_Take:
        "channel.take"
    case SsaOp.Op_Count:
        "invalid"
    }

    fun memory_read(op: SsaOp) -> bool =
    op == SsaOp.Length || op == SsaOp.Read_Ref || op == SsaOp.Load || op == SsaOp.Load_Checked

