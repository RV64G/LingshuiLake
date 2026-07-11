`include "mycpu_bus_types.svh"

// Slot1 simple-ALU serialized commit boundary.
//
// The external debug/Difftest interface is single-commit.  This queue preserves
// the existing bring-up behavior: slot1 waits until its older slot0 reaches WB,
// then retires on the next empty commit cycle.
module slot1_commit_queue(
    input  wire                         clk,
    input  wire                         reset,

    input  slot1_commit_entry_t         slot1_issue_entry,
    input  wire                         slot1_flush_req,

    input  wire ws_to_rf_bus_t          wb_ws_to_rf_bus,
    input  wire[31:0]                   wb_debug_wb_pc,
    input  wire[ 3:0]                   wb_debug_wb_rf_we,
    input  wire[ 4:0]                   wb_debug_wb_rf_wnum,
    input  wire[31:0]                   wb_debug_wb_rf_wdata,
    input  wire [`DIFFTEST_COMMIT_BUS_WD -1:0] wb_difftest_commit_bus,
    input  wire[63:0]                   difftest_timer_64,

    output slot1_commit_status_t        slot1_commit_status,
    output wire ws_to_rf_bus_t          commit_ws_to_rf_bus,
    output wire[31:0]                   commit_debug_wb_pc,
    output wire[ 3:0]                   commit_debug_wb_rf_we,
    output wire[ 4:0]                   commit_debug_wb_rf_wnum,
    output wire[31:0]                   commit_debug_wb_rf_wdata,
    output wire [`DIFFTEST_COMMIT_BUS_WD -1:0] commit_difftest_commit_bus
);

slot1_commit_entry_t slot1_pending_entry;
reg                  slot1_wait_seen;

wire wb_commit_valid = wb_difftest_commit_bus[`DIFFTEST_COMMIT_BUS_WD-1];
wire slot1_wait_hit = slot1_pending_entry.valid
                   && wb_commit_valid
                   && (wb_debug_wb_pc == slot1_pending_entry.wait_pc)
                   && !slot1_flush_req;
wire slot1_commit_fire = slot1_pending_entry.valid && slot1_wait_seen && !wb_commit_valid;

assign slot1_commit_status.valid      = slot1_pending_entry.valid;
assign slot1_commit_status.older_seen = slot1_wait_seen;
assign slot1_commit_status.wait_pc    = slot1_pending_entry.wait_pc;
assign slot1_commit_status.pc         = slot1_pending_entry.pc;
assign slot1_commit_status.rf_we      = slot1_pending_entry.rf_we;
assign slot1_commit_status.rf_waddr   = slot1_pending_entry.rf_waddr;
assign slot1_commit_status.rf_wdata   = slot1_pending_entry.rf_wdata;

always @(posedge clk) begin
    if (reset || slot1_flush_req) begin
        slot1_pending_entry <= '0;
        slot1_wait_seen     <= 1'b0;
    end
    else begin
        if (slot1_issue_entry.valid) begin
            slot1_pending_entry <= slot1_issue_entry;
            slot1_wait_seen     <= 1'b0;
        end
        else begin
            if (slot1_wait_hit) begin
                slot1_wait_seen <= 1'b1;
            end
            else if (slot1_commit_fire) begin
                slot1_pending_entry.valid <= 1'b0;
                slot1_wait_seen           <= 1'b0;
            end
        end
    end
end

assign commit_ws_to_rf_bus.rf_we    = slot1_commit_fire ? slot1_pending_entry.rf_we    : wb_ws_to_rf_bus.rf_we;
assign commit_ws_to_rf_bus.rf_waddr = slot1_commit_fire ? slot1_pending_entry.rf_waddr : wb_ws_to_rf_bus.rf_waddr;
assign commit_ws_to_rf_bus.rf_wdata = slot1_commit_fire ? slot1_pending_entry.rf_wdata : wb_ws_to_rf_bus.rf_wdata;

assign commit_debug_wb_pc       = slot1_commit_fire ? slot1_pending_entry.pc : wb_debug_wb_pc;
assign commit_debug_wb_rf_we    = slot1_commit_fire ? {4{slot1_pending_entry.rf_we}} : wb_debug_wb_rf_we;
assign commit_debug_wb_rf_wnum  = slot1_commit_fire ? slot1_pending_entry.rf_waddr : wb_debug_wb_rf_wnum;
assign commit_debug_wb_rf_wdata = slot1_commit_fire ? slot1_pending_entry.rf_wdata : wb_debug_wb_rf_wdata;

wire [`DIFFTEST_COMMIT_BUS_WD -1:0] slot1_difftest_commit_bus = {
    1'b1,
    1'b0,
    1'b0,
    6'b0,
    slot1_pending_entry.pc,
    {4{slot1_pending_entry.rf_we}},
    slot1_pending_entry.rf_waddr,
    slot1_pending_entry.rf_wdata,
    1'b0,
    1'b0,
    1'b0,
    {`TLB_IDX_W{1'b0}},
    1'b0,
    32'b0,
    8'b0,
    32'b0,
    32'b0,
    difftest_timer_64
};

assign commit_difftest_commit_bus = slot1_commit_fire ? slot1_difftest_commit_bus
                                                       : wb_difftest_commit_bus;

endmodule
