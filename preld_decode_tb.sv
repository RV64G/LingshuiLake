`timescale 1ns / 1ps
`include "mycpu_bus_types.svh"

module preld_decode_tb;
    reg [31:0] inst;
    decode_fields_t fields;
    decode_inst_t inst_dec;
    decode_ctrl_t ctrl;
    decode_info_t dec;

    decode_unit dut (
        .inst(inst),
        .fields(fields),
        .inst_dec(inst_dec),
        .ctrl(ctrl),
        .dec(dec)
    );

    task automatic check_preld(input [4:0] hint);
        begin
            inst = {6'h0a, 4'hb, 12'h123, 5'd7, hint};
            #1;
            if (!inst_dec.preld || !dec.valid_inst || !dec.misc)
                $fatal(1, "PRELD hint %0d was not decoded as a legal misc instruction", hint);
            if (fields.i12 != 12'h123 || fields.rj != 5'd7 || fields.rd != hint)
                $fatal(1, "PRELD fields were decoded incorrectly");
            if (dec.alu || dec.branch || dec.mem || dec.csr || dec.tlb
                    || dec.cache || dec.barrier || dec.exception || dec.privileged)
                $fatal(1, "PRELD acquired an architectural side-effect class");
            if (ctrl.need_si12 || ctrl.src2_is_imm || ctrl.alu_op != '0)
                $fatal(1, "no-op PRELD unexpectedly generated an address/ALU operation");
        end
    endtask

    initial begin
        check_preld(5'd0);
        check_preld(5'd8);
        check_preld(5'd31);

        inst = 32'b0;
        #1;
        if (inst_dec.preld)
            $fatal(1, "non-PRELD instruction decoded as PRELD");

        $display("PRELD_DECODE_PASS");
        $finish;
    end
endmodule
