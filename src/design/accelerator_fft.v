module accelerator_fft #(
    parameter integer LOG_MAX_N   = 32,
    parameter integer MEM_WIDTH = 32,
    parameter integer ADDR_WIDTH = 32,
    localparam LOG_MAX_FFT_STAGES = $clog2(LOG_MAX_N)
) (
    input wire clk,
    input wire resetn,

    // Control input
    input wire reset_accel,
    input wire enable_accel,

    // Data input
    input wire [LOG_MAX_N-1:0] number_data,
    input  wire [LOG_MAX_FFT_STAGES-1:0] fft_stages,

    // Memory interface - REAL bank, Port A (read/write)
    output reg  [ 4-1:0] mem_re_wstrb_a,
    input  wire [32-1:0] mem_re_rdata_a,
    output reg  [32-1:0] mem_re_wdata_a,
    output reg  [32-1:0] mem_re_addr_a,

    // Memory interface - REAL bank, Port B (read-only)
    input  wire [32-1:0] mem_re_rdata_b,
    output reg  [32-1:0] mem_re_addr_b,

    // Memory interface - IMAGINARY bank, Port A (read/write)
    output reg  [ 4-1:0] mem_im_wstrb_a,
    input  wire [32-1:0] mem_im_rdata_a,
    output reg  [32-1:0] mem_im_wdata_a,
    output reg  [32-1:0] mem_im_addr_a,

    // Memory interface - IMAGINARY bank, Port B (read-only)
    input  wire [32-1:0] mem_im_rdata_b,
    output reg  [32-1:0] mem_im_addr_b,

    // Data output
    output reg fft_finished
);

  /*----------------------------------------------------------------------------------------
        Iteration 5: 3-cycle butterfly with dual-port memory
        
        READ_W_M:        Port A reads twiddle               (1 cycle, once per stage)
        BF_READ_UV:      Port A reads u, Port B reads v     (1 cycle) -- simultaneous!
        BF_COMPUTE_WR_E: compute, write E via Port A         (1 cycle)
        BF_WRITE_O:      write O via Port A                  (1 cycle)
        
        Total per butterfly: 3 cycles
        Per stage: 1 (READ_W_M) + N/2 * 3
        For N=32, 5 stages: 5 * (1 + 16*3) = 245 cycles
    ----------------------------------------------------------------------------------------*/
  parameter INIT            = 3'd0;
  parameter READ_W_M        = 3'd1;
  parameter BF_READ_UV      = 3'd2;   // Read u AND v simultaneously via dual ports
  parameter BF_COMPUTE_WR_E = 3'd3;
  parameter BF_WRITE_O      = 3'd4;
  parameter FINISH          = 3'd5;

  // State registers
  reg [2:0] state_reg;
  reg [2:0] next_state;

  // FFT variables - Registers
  reg [LOG_MAX_N-1:0] m;
  reg [LOG_MAX_FFT_STAGES-1:0] stage;
  reg [LOG_MAX_N-1:0] base;
  reg [LOG_MAX_N-2:0] k;
  reg [LOG_MAX_N-2:0] half;
  reg signed [MEM_WIDTH-1:0] w_re;
  reg signed [MEM_WIDTH-1:0] w_im;
  reg signed [MEM_WIDTH-1:0] w_m_re;
  reg signed [MEM_WIDTH-1:0] w_m_im;
  reg signed [MEM_WIDTH-1:0] u_re;
  reg signed [MEM_WIDTH-1:0] u_im;
  reg signed [MEM_WIDTH-1:0] v_re;
  reg signed [MEM_WIDTH-1:0] v_im;
  reg signed [MEM_WIDTH-1:0] o_re;
  reg signed [MEM_WIDTH-1:0] o_im;

  // Wires for loop control
  wire [LOG_MAX_FFT_STAGES-1:0] next_stage;
  wire [LOG_MAX_N-1:0] next_base;
  wire [LOG_MAX_N-2:0] next_k;
  wire [ADDR_WIDTH-1:0] start_input_address;
  wire [ADDR_WIDTH-1:0] mem_addr_base_k;
  wire [ADDR_WIDTH-1:0] mem_addr_base_k_plus_half;

  // Butterfly computation wires
  wire signed [MEM_WIDTH-1:0] t_re;
  wire signed [MEM_WIDTH-1:0] t_im;
  wire signed [MEM_WIDTH-1:0] e_re;
  wire signed [MEM_WIDTH-1:0] e_im;
  wire signed [MEM_WIDTH-1:0] o_re_w;
  wire signed [MEM_WIDTH-1:0] o_im_w;
  wire signed [MEM_WIDTH-1:0] w_re_comb;
  wire signed [MEM_WIDTH-1:0] w_im_comb;

  // Operand isolation
  wire compute_en;
  wire signed [MEM_WIDTH-1:0] v_re_g, v_im_g, w_re_g, w_im_g, w_m_re_g, w_m_im_g;

  localparam SCALE = 12;

  /*----------------------------------------------------------------------------------------
        Operand isolation
    ----------------------------------------------------------------------------------------*/
  assign compute_en = (state_reg == BF_COMPUTE_WR_E);
  assign v_re_g   = compute_en ? v_re   : '0;
  assign v_im_g   = compute_en ? v_im   : '0;
  assign w_re_g   = compute_en ? w_re   : '0;
  assign w_im_g   = compute_en ? w_im   : '0;
  assign w_m_re_g = compute_en ? w_m_re : '0;
  assign w_m_im_g = compute_en ? w_m_im : '0;

  /*----------------------------------------------------------------------------------------
        Butterfly computation - fully combinational
    ----------------------------------------------------------------------------------------*/
  assign t_re = (v_re_g * w_re_g - v_im_g * w_im_g) >>> SCALE;
  assign t_im = (v_re_g * w_im_g + v_im_g * w_re_g) >>> SCALE;
  assign e_re = u_re + t_re;
  assign e_im = u_im + t_im;
  assign o_re_w = u_re - t_re;
  assign o_im_w = u_im - t_im;
  assign w_re_comb = (w_re_g * w_m_re_g - w_im_g * w_m_im_g) >>> SCALE;
  assign w_im_comb = (w_re_g * w_m_im_g + w_im_g * w_m_re_g) >>> SCALE;

  /*----------------------------------------------------------------------------------------
        FSM - State transition
    ----------------------------------------------------------------------------------------*/
  always @(posedge clk) begin
    if (reset_accel) state_reg <= INIT;
    else state_reg <= next_state;
  end

  // Loop control
  assign butterfly_loop_finished = next_k == half;
  assign base_loop_finished = next_base == number_data;
  assign stage_loop_finished = stage == fft_stages;
  assign next_k = k + 1;
  assign next_base = base + m;
  assign next_stage = stage + 1;

  // Next state logic
  always @(*) begin
    case (state_reg)
      INIT:
        if (enable_accel)
          if (number_data[LOG_MAX_N-1:1] == 0)
            next_state = FINISH;
          else
            next_state = READ_W_M;
        else
          next_state = INIT;
      READ_W_M:         next_state = BF_READ_UV;
      BF_READ_UV:       next_state = BF_COMPUTE_WR_E;
      BF_COMPUTE_WR_E:  next_state = BF_WRITE_O;
      BF_WRITE_O:
        if (butterfly_loop_finished && base_loop_finished && stage_loop_finished)
          next_state = FINISH;
        else if (butterfly_loop_finished && base_loop_finished)
          next_state = READ_W_M;
        else
          next_state = BF_READ_UV;
      FINISH:
        if (!enable_accel)
          next_state = INIT;
        else
          next_state = FINISH;
      default: next_state = INIT;
    endcase
  end

  /*----------------------------------------------------------------------------------------
        FSM - Sequential logic
    ----------------------------------------------------------------------------------------*/
  always @(posedge clk) begin
    if (reset_accel) begin
      stage <= 'b1;
      m <= 'd2;
      half <= 'b1;
      base <= '0;
      w_re <= 'b1 << SCALE;
      w_im <= '0;
      k <= '0;
      w_m_re <= '0;
      w_m_im <= '0;
      u_re <= '0;
      u_im <= '0;
      v_re <= '0;
      v_im <= '0;
      o_re <= '0;
      o_im <= '0;
      fft_finished <= '0;
    end else begin
      case (state_reg)
        INIT: begin
          stage <= 'b1;
          m <= 'd2;
          half <= 'b1;
          base <= '0;
          w_re <= 'b1 << SCALE;
          w_im <= '0;
          k <= '0;
          w_m_re <= '0;
          w_m_im <= '0;
          u_re <= '0;
          u_im <= '0;
          v_re <= '0;
          v_im <= '0;
          o_re <= '0;
          o_im <= '0;
          fft_finished <= '0;
        end
        READ_W_M: begin
          // Latch twiddle factor from Port A (addr set in combinational block)
          w_m_re <= mem_re_rdata_a;
          w_m_im <= mem_im_rdata_a;
        end
        BF_READ_UV: begin
          // Port A reads u, Port B reads v — simultaneously!
          u_re <= mem_re_rdata_a;
          u_im <= mem_im_rdata_a;
          v_re <= mem_re_rdata_b;
          v_im <= mem_im_rdata_b;
        end
        BF_COMPUTE_WR_E: begin
          // Register o for writing next cycle
          o_re <= o_re_w;
          o_im <= o_im_w;
          // Update twiddle factor
          w_re <= w_re_comb;
          w_im <= w_im_comb;
        end
        BF_WRITE_O: begin
          if (butterfly_loop_finished && base_loop_finished) begin
            stage <= next_stage;
            m <= 1 << next_stage;
            half <= 1 << stage;
            w_re <= 'b1 << SCALE;
            w_im <= '0;
            base <= '0;
            k <= '0;
          end else if (butterfly_loop_finished) begin
            w_re <= 'b1 << SCALE;
            w_im <= '0;
            base <= next_base;
            k <= '0;
          end else begin
            k <= next_k;
          end
        end
        FINISH: begin
          fft_finished <= 1'b1;
        end
        default: ;
      endcase
    end
  end

  /*----------------------------------------------------------------------------------------
        Memory output logic - drives both ports on both banks
    ----------------------------------------------------------------------------------------*/
  assign start_input_address = fft_stages;
  assign mem_addr_base_k = base + k;
  assign mem_addr_base_k_plus_half = base + k + half;

  always @(*) begin
    // Port A defaults (read/write)
    mem_re_wstrb_a = 4'b0000;
    mem_re_wdata_a = '0;
    mem_re_addr_a  = '0;
    mem_im_wstrb_a = 4'b0000;
    mem_im_wdata_a = '0;
    mem_im_addr_a  = '0;
    // Port B defaults (read-only)
    mem_re_addr_b  = '0;
    mem_im_addr_b  = '0;

    case (state_reg)
      INIT: ;
      READ_W_M: begin
        // Port A reads twiddle factor
        mem_re_addr_a = stage - 1;
        mem_im_addr_a = stage - 1;
      end
      BF_READ_UV: begin
        // Port A reads u at base+k
        mem_re_addr_a = start_input_address + mem_addr_base_k;
        mem_im_addr_a = start_input_address + mem_addr_base_k;
        // Port B reads v at base+k+half — SIMULTANEOUS with u read!
        mem_re_addr_b = start_input_address + mem_addr_base_k_plus_half;
        mem_im_addr_b = start_input_address + mem_addr_base_k_plus_half;
      end
      BF_COMPUTE_WR_E: begin
        // Port A writes E at base+k
        mem_re_wstrb_a = 4'b1111;
        mem_re_addr_a  = start_input_address + mem_addr_base_k;
        mem_re_wdata_a = e_re;
        mem_im_wstrb_a = 4'b1111;
        mem_im_addr_a  = start_input_address + mem_addr_base_k;
        mem_im_wdata_a = e_im;
      end
      BF_WRITE_O: begin
        // Port A writes O at base+k+half
        mem_re_wstrb_a = 4'b1111;
        mem_re_addr_a  = start_input_address + mem_addr_base_k_plus_half;
        mem_re_wdata_a = o_re;
        mem_im_wstrb_a = 4'b1111;
        mem_im_addr_a  = start_input_address + mem_addr_base_k_plus_half;
        mem_im_wdata_a = o_im;
      end
      FINISH: ;
      default: ;
    endcase
  end

endmodule
