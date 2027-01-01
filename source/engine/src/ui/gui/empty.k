package gui

import "input"
import "textinput"

pub fun empty_context() -> Context {
    return {
        pointer: input.empty_button(), native: textinput.empty_session()
    }
}
