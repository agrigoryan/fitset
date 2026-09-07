import Fitset

// Linked from the C lifecycle fixture; it owns and releases every native object.
@_silgen_name("fitset_fixture") func fixture() -> Int32

precondition(fitset_abi_version() == 1)

var options = fitset_options()
fitset_options_default(&options)
precondition(options.struct_size == MemoryLayout<fitset_options>.size)

precondition(fixture() == 0)
print("Swift/C model, solver and lifecycle: PASS")
