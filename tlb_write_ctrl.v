module tlb_write_ctrl(
    input  wire        inst_tlbfill,
    input  wire        inst_tlbwr,
    input  wire        csr_tlbidx_ne,
    input  wire [ 5:0] csr_estat_ecode,
    output wire        write_e
);

wire is_tlbr_refill = (csr_estat_ecode == 6'h3f);

// TLBR refill creates a searchable entry even when both page halves are invalid;
// the retry then reports PIL/PIS/PIF from the matched invalid entry. Normal TLBWR
// follows TLBIDX.NE, matching the architectural software update path.
assign write_e = (inst_tlbfill || inst_tlbwr)
               && (is_tlbr_refill || ~csr_tlbidx_ne);

endmodule
