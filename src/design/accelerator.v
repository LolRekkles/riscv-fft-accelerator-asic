/*##########################################################################
###
### Accelerator module with dual-port dual-bank memory
###
###     Iteration 5: Each bank (real, imaginary) has two read ports:
###       - Port A: shared between RISC-V and accelerator (read/write)
###       - Port B: accelerator-only (read-only, used for simultaneous v read)
###
###     This enables 3-cycle butterflies: read u+v in 1 cycle instead of 2.
###
###     Memory map (unchanged from RISC-V perspective):
###     iomem_accel[0] | 0x0300_0000: CSR (reset, enable, done)
###     iomem_accel[1] | 0x0300_0004: number_data (N)
###     iomem_accel[2] | 0x0300_0008: fft_stages
###     iomem_accel[3] | 0x0300_000C: GPIO
###
###     MEM[0]  | 0x0300_0010: even offset -> mem_re[0]
###     MEM[1]  | 0x0300_0014: odd offset  -> mem_im[0]
###     ...
###
##########################################################################*/

module accelerator (
    input  wire        clk,
    input  wire        resetn,
    input  wire        iomem_valid,
    output wire        iomem_ready,
    input  wire [ 3:0] iomem_wstrb,
    input  wire [31:0] iomem_addr,
    input  wire [31:0] iomem_wdata,
    output wire [31:0] iomem_rdata
);

  /*----------------------------------------------------------------------------------------
        SIGNALS DECLARATION
    ----------------------------------------------------------------------------------------*/

  localparam NUM_REGS = 4;
  localparam NUM_REGS_WIDTH = $clog2(NUM_REGS);

  localparam MEM_DEPTH = 64;
  localparam ADDR_WIDTH = $clog2(MEM_DEPTH);

  localparam LOG_MAX_N = 32;
  localparam LOG_MAX_FFT_STAGES = $clog2(LOG_MAX_N);
  integer i;

  // Accelerator execution control
  wire reset_accel;
  wire enable_accel;
  wire finished_accel;

  // FFT parameters
  wire [LOG_MAX_N-1:0] number_data;
  wire [LOG_MAX_FFT_STAGES-1:0] fft_stages;

  // Real bank - Port A signals (shared RISC-V / accel)
  wire [ADDR_WIDTH-1:0] mem_re_addr_a;
  wire [31:0] mem_re_rdata_a;
  wire [31:0] mem_re_wdata_a;
  wire [3:0]  mem_re_wstrb_a;

  // Real bank - Port B signals (accel read-only)
  wire [ADDR_WIDTH-1:0] mem_re_addr_b;
  wire [31:0] mem_re_rdata_b;

  // Imaginary bank - Port A signals (shared RISC-V / accel)
  wire [ADDR_WIDTH-1:0] mem_im_addr_a;
  wire [31:0] mem_im_rdata_a;
  wire [31:0] mem_im_wdata_a;
  wire [3:0]  mem_im_wstrb_a;

  // Imaginary bank - Port B signals (accel read-only)
  wire [ADDR_WIDTH-1:0] mem_im_addr_b;
  wire [31:0] mem_im_rdata_b;

  // Accelerator-side Port A signals
  wire [3:0]  accel_re_wstrb_a;
  wire [31:0] accel_re_wdata_a;
  wire [31:0] accel_re_addr_a;
  wire [3:0]  accel_im_wstrb_a;
  wire [31:0] accel_im_wdata_a;
  wire [31:0] accel_im_addr_a;

  // Accelerator-side Port B signals (addr only, read-only)
  wire [31:0] accel_re_addr_b;
  wire [31:0] accel_im_addr_b;

  // IOMEM access signals
  wire iomem_access_accelerator;
  wire iomem_access_conf;
  wire iomem_access_mem;
  reg iomem_conf_ready;
  reg iomem_mem_ready;
  reg [31:0] iomem_conf_rdata;

  // Configuration register array
  reg [31:0] iomem_accel[NUM_REGS-1:0];
  wire [NUM_REGS_WIDTH-1:0] iomem_accel_addr;

  // Address decoding
  wire [31:0] iomem_mem_offset;
  wire        iomem_mem_is_re;
  wire [ADDR_WIDTH-1:0] iomem_bank_addr;

  /*----------------------------------------------------------------------------------------
        DUAL-PORT DUAL-BANK MEMORY INSTANCES
    ----------------------------------------------------------------------------------------*/

  // Real part memory bank (dual-port)
  accelerator_mem_dp #(
      .MEM_DEPTH(MEM_DEPTH)
  ) mem_re (
      .clk     (clk),
      // Port A (shared RISC-V / accelerator)
      .wen_a   (mem_re_wstrb_a),
      .addr_a  (mem_re_addr_a),
      .wdata_a (mem_re_wdata_a),
      .rdata_a (mem_re_rdata_a),
      // Port B (accelerator read-only)
      .addr_b  (mem_re_addr_b),
      .rdata_b (mem_re_rdata_b)
  );

  // Imaginary part memory bank (dual-port)
  accelerator_mem_dp #(
      .MEM_DEPTH(MEM_DEPTH)
  ) mem_im (
      .clk     (clk),
      // Port A (shared RISC-V / accelerator)
      .wen_a   (mem_im_wstrb_a),
      .addr_a  (mem_im_addr_a),
      .wdata_a (mem_im_wdata_a),
      .rdata_a (mem_im_rdata_a),
      // Port B (accelerator read-only)
      .addr_b  (mem_im_addr_b),
      .rdata_b (mem_im_rdata_b)
  );

  // FFT accelerator engine with dual-port interface
  accelerator_fft #(
      .LOG_MAX_N (LOG_MAX_N),
      .MEM_WIDTH (32),
      .ADDR_WIDTH(ADDR_WIDTH)
  ) fft (
      .clk(clk),
      .resetn(resetn),

      .reset_accel (reset_accel),
      .enable_accel(enable_accel),

      .number_data(number_data),
      .fft_stages (fft_stages[LOG_MAX_FFT_STAGES-1:0]),

      // Real bank - Port A
      .mem_re_wstrb_a(accel_re_wstrb_a),
      .mem_re_rdata_a(mem_re_rdata_a),
      .mem_re_wdata_a(accel_re_wdata_a),
      .mem_re_addr_a (accel_re_addr_a),
      // Real bank - Port B
      .mem_re_rdata_b(mem_re_rdata_b),
      .mem_re_addr_b (accel_re_addr_b),

      // Imaginary bank - Port A
      .mem_im_wstrb_a(accel_im_wstrb_a),
      .mem_im_rdata_a(mem_im_rdata_a),
      .mem_im_wdata_a(accel_im_wdata_a),
      .mem_im_addr_a (accel_im_addr_a),
      // Imaginary bank - Port B
      .mem_im_rdata_b(mem_im_rdata_b),
      .mem_im_addr_b (accel_im_addr_b),

      .fft_finished(finished_accel)
  );

  /*----------------------------------------------------------------------------------------
        INTERFACE LOGIC
    ----------------------------------------------------------------------------------------*/

  assign reset_accel  = iomem_accel[0][0];
  assign enable_accel = iomem_accel[0][1];
  assign number_data  = iomem_accel[1][LOG_MAX_N-1:0];
  assign fft_stages   = iomem_accel[2][LOG_MAX_FFT_STAGES-1:0];

  assign iomem_access_accelerator = iomem_valid && iomem_addr[31:24] == 8'h03;
  assign iomem_access_conf = iomem_access_accelerator && (iomem_addr[23:0] >> 2) < NUM_REGS;
  assign iomem_access_mem  = iomem_access_accelerator && (iomem_addr[23:0] >> 2) >= NUM_REGS;

  // Address decoding: even offsets -> mem_re, odd offsets -> mem_im
  assign iomem_mem_offset = iomem_addr[23:2] - NUM_REGS;
  assign iomem_mem_is_re  = ~iomem_mem_offset[0];
  assign iomem_bank_addr  = iomem_mem_offset[ADDR_WIDTH:1];

  assign iomem_accel_addr = iomem_addr >> 2;

  // IOMEM ready and read data
  assign iomem_ready = iomem_access_conf ? iomem_conf_ready : (iomem_access_mem ? iomem_mem_ready : 1'b0);
  assign iomem_rdata = iomem_access_conf ? iomem_conf_rdata :
                       (iomem_access_mem ? (iomem_mem_is_re ? mem_re_rdata_a : mem_im_rdata_a) : 32'b0);

  /*----------------------------------------------------------------------------------------
        MEMORY ACCESS MUX: RISC-V (Port A) vs ACCELERATOR (Port A + Port B)
    ----------------------------------------------------------------------------------------*/

  // Port A: muxed between RISC-V and accelerator
  assign mem_re_addr_a  = iomem_access_mem ? iomem_bank_addr :
                                             accel_re_addr_a[ADDR_WIDTH-1:0];
  assign mem_re_wdata_a = iomem_access_mem ? iomem_wdata : accel_re_wdata_a;
  assign mem_re_wstrb_a = iomem_access_mem ? (iomem_mem_is_re ? iomem_wstrb : 4'b0000) :
                                             accel_re_wstrb_a;

  assign mem_im_addr_a  = iomem_access_mem ? iomem_bank_addr :
                                             accel_im_addr_a[ADDR_WIDTH-1:0];
  assign mem_im_wdata_a = iomem_access_mem ? iomem_wdata : accel_im_wdata_a;
  assign mem_im_wstrb_a = iomem_access_mem ? (~iomem_mem_is_re ? iomem_wstrb : 4'b0000) :
                                             accel_im_wstrb_a;

  // Port B: accelerator only (read-only, no mux needed)
  assign mem_re_addr_b = accel_re_addr_b[ADDR_WIDTH-1:0];
  assign mem_im_addr_b = accel_im_addr_b[ADDR_WIDTH-1:0];

  /*----------------------------------------------------------------------------------------
        CONFIGURATION REGISTER ACCESS
    ----------------------------------------------------------------------------------------*/

  always @(posedge clk) begin
    if (!resetn) begin
      for (i = 0; i < NUM_REGS; i = i + 1) iomem_accel[i] <= 0;
      iomem_conf_ready <= 0;
      iomem_mem_ready  <= 0;
    end else begin
      iomem_accel[0][2] <= finished_accel;

      if (iomem_access_conf && !iomem_conf_ready) begin
        iomem_conf_ready <= 1;
        iomem_conf_rdata <= iomem_accel[iomem_accel_addr];
        if (iomem_wstrb[0]) iomem_accel[iomem_accel_addr][7:0]   <= iomem_wdata[7:0];
        if (iomem_wstrb[1]) iomem_accel[iomem_accel_addr][15:8]  <= iomem_wdata[15:8];
        if (iomem_wstrb[2]) iomem_accel[iomem_accel_addr][23:16] <= iomem_wdata[23:16];
        if (iomem_wstrb[3]) iomem_accel[iomem_accel_addr][31:24] <= iomem_wdata[31:24];
      end else begin
        iomem_conf_ready <= 0;
      end

      if (iomem_access_mem && !iomem_mem_ready) begin
        iomem_mem_ready <= 1'b1;
      end else begin
        iomem_mem_ready <= 1'b0;
      end
    end
  end

endmodule
