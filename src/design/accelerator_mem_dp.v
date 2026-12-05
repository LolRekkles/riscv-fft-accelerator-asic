// Dual-port register file for the accelerator
// Port A: shared between RISC-V access and accelerator
// Port B: accelerator-only (used for simultaneous read of v during BF_READ_UV)

module accelerator_mem_dp #(
    parameter  MEM_DEPTH = 64,
    localparam ADDR_MEM_WIDTH = $clog2(MEM_DEPTH)
) (
    input wire clk,
    // Port A
    input wire [3:0] wen_a,
    input wire [ADDR_MEM_WIDTH-1:0] addr_a,
    input wire [31:0] wdata_a,
    output wire [31:0] rdata_a,
    // Port B (read-only for accelerator)
    input wire [ADDR_MEM_WIDTH-1:0] addr_b,
    output wire [31:0] rdata_b
);
    reg [31:0] mem [0:MEM_DEPTH-1];

    // Asynchronous reads on both ports
    assign rdata_a = mem[addr_a];
    assign rdata_b = mem[addr_b];

    // Synchronous writes on port A only
    always @(posedge clk) begin
        if (wen_a[0]) mem[addr_a][ 7: 0] <= wdata_a[ 7: 0];
        if (wen_a[1]) mem[addr_a][15: 8] <= wdata_a[15: 8];
        if (wen_a[2]) mem[addr_a][23:16] <= wdata_a[23:16];
        if (wen_a[3]) mem[addr_a][31:24] <= wdata_a[31:24];
    end
endmodule
