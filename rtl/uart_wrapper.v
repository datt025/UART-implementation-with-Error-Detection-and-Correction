// =============================================================================
// uart_wrapper - gop uart_avalon + uart_csr + uart_st thanh 1 module
//
// UART (Hamming SEC-DED, oversampling 16x) + Avalon-MM CSR + Avalon-ST cho IP DMA
// Reset: reset_n muc thap (dung chung chuan Avalon/Platform Designer)
//   - s_*     : Avalon-MM slave (CSR)                (truoc day: uart_csr)
//   - st_tx_* : Avalon-ST sink   (MM->ST -> UART TX) (truoc day: uart_st)
//   - st_rx_* : Avalon-ST source (UART RX -> ST->MM) (truoc day: uart_st)
//
// Register map (word address):
//   0 CTRL    W: [0] TX_START (tu xoa), [1] RX_START (tu xoa)
//             RW:[2] TX_IRQ_EN, [3] RX_IRQ_EN
//   1 STATUS  R : [0] tx_busy [1] rx_busy [2] tx_done [3] rx_done
//                 [4] tx_full [5] tx_empty [6] rx_full [7] rx_empty
//                 [8] rx_sec  [9] rx_ded
//             W1C:[2] xoa tx_done, [3] xoa rx_done
//   2 BAUD_DIV RW: [15:0] so chu ky clk giua 2 xung en_16x = round(f_clk / (16*baud));
//                  0 coi nhu 1; ghi khi tx_busy|rx_busy bi bo qua; doi luc UART dang
//                  truyen/nhan co the lam hong khung dang chay -> chi doi khi UART ranh
//   3 TX_LEN  RW: so byte can gui    (giam dan khi dang chay)
//   4 reserved (doc 0)
//   5 RX_LEN  RW: so byte can nhan   (giam dan khi dang chay)
//   6 TX_DATA W : CPU day 1 byte vao TX FIFO (chi khi kenh TX khong chay)
//   7 RX_DATA R : CPU lay 1 byte tu RX FIFO  (chi khi kenh RX khong chay)
// Ghi TX_LEN/RX_LEN khi kenh tuong ung dang busy se bi bo qua.
//
// Avalon-MM: fixed readLatency = 1, ghi khong wait.
// Avalon-ST: 8 bit, readyLatency = 0; RX source co sop/eop.
// =============================================================================
module uart_wrapper #(
  parameter SYS_CLK    = 50000000,     // Hz, chi dung de tinh baud_div sau reset
  parameter RESET_BAUD = 115200        // baud mac dinh sau reset
) (
  input         clk, reset_n,

  // Avalon-MM slave (CSR)
  input  [2:0]  s_address,
  input         s_read,
  input         s_write,
  input  [31:0] s_writedata,
  output [31:0] s_readdata,

  // Avalon-ST sink (TX)
  input  [7:0]  st_tx_data,
  input         st_tx_valid,
  output        st_tx_ready,
  input         st_tx_sop,              // SGDMA luon xuat sop/eop; khong dung, do dai tinh theo TX_LEN
  input         st_tx_eop,

  // Avalon-ST source (RX)
  output [7:0]  st_rx_data,
  output        st_rx_valid,
  input         st_rx_ready,
  output        st_rx_sop,
  output        st_rx_eop,

  output        irq,

  // chan UART
  input         rx_pin,
  output        tx_pin
);
  wire reset = ~reset_n;
  localparam [15:0] RESET_DIV = (SYS_CLK + 8 * RESET_BAUD) / (16 * RESET_BAUD);

  // ---- phia FIFO cua uart_core
  wire        uart_send, uart_receive;
  wire [7:0]  uart_send_data, uart_receive_data;
  wire        tx_full, tx_empty, rx_full, rx_empty, rx_sec, rx_ded;
  wire [15:0] baud_div;

  // ---- CSR <-> ST (noi bo)
  wire        tx_en, rx_en, rx_last, tx_fire, rx_fire;

  // ---- 2 nguon day/lay byte: stream (khoi ST) va CPU truc tiep (khoi CSR)
  //      loai tru nhau: stream chi chay khi busy, CPU chi khi !busy
  wire        st_send, st_receive;
  wire [7:0]  st_send_data;
  wire        cpu_send, cpu_pop;
  wire [7:0]  cpu_send_data;

  assign uart_send      = st_send | cpu_send;
  assign uart_send_data = st_send ? st_send_data : cpu_send_data;
  assign uart_receive   = st_receive | cpu_pop;

  uart_core u_core (
    .clk(clk),
    .reset(reset),
    .baud_div(baud_div),
    .send_data(uart_send_data),
    .send(uart_send),
    .receive(uart_receive),
    .receive_data(uart_receive_data),
    .rx_pin(rx_pin),
    .tx_pin(tx_pin),
    .rx_sec(rx_sec),
    .rx_ded(rx_ded),
    .tx_full(tx_full),
    .rx_full(rx_full),
    .tx_empty(tx_empty),
    .rx_empty(rx_empty)
  );

  // ===========================================================================
  // ======================== CSR (truoc day: uart_csr) ========================
  // ===========================================================================

  // ---------------------------------------------------------------- thanh ghi
  reg        tx_busy, rx_busy, tx_done, rx_done;
  reg        tx_irq_en, rx_irq_en;
  reg [15:0] baud_div_r;
  reg [31:0] tx_len, rx_len;

  assign tx_en    = tx_busy;
  assign rx_en    = rx_busy;
  assign rx_last  = (rx_len == 32'd1);
  assign baud_div = baud_div_r;

  // ---------------------------------------------------------------- CPU truc tiep
  assign cpu_send      = s_write && (s_address == 3'd6) && !tx_busy;
  assign cpu_send_data = s_writedata[7:0];
  assign cpu_pop       = s_read  && (s_address == 3'd7) && !rx_busy;

  // ---------------------------------------------------------------- ghi + dem
  always @(posedge clk or posedge reset) begin
    if (reset) begin
      tx_busy <= 1'b0;  rx_busy <= 1'b0;
      tx_done <= 1'b0;  rx_done <= 1'b0;
      tx_irq_en <= 1'b0; rx_irq_en <= 1'b0;
      baud_div_r <= RESET_DIV;
      tx_len <= 32'd0;  rx_len <= 32'd0;
    end
    else begin
      // ---- ghi CSR
      if (s_write) begin
        case (s_address)
          3'd0: begin
            tx_irq_en <= s_writedata[2];
            rx_irq_en <= s_writedata[3];
            if (s_writedata[0] && !tx_busy && (tx_len != 32'd0)) begin
              tx_busy <= 1'b1;
              tx_done <= 1'b0;
            end
            if (s_writedata[1] && !rx_busy && (rx_len != 32'd0)) begin
              rx_busy <= 1'b1;
              rx_done <= 1'b0;
            end
          end
          3'd1: begin
            if (s_writedata[2]) tx_done <= 1'b0;
            if (s_writedata[3]) rx_done <= 1'b0;
          end
          3'd2: if (!tx_busy && !rx_busy) baud_div_r <= s_writedata[15:0];
          3'd3: if (!tx_busy) tx_len <= s_writedata;
          3'd5: if (!rx_busy) rx_len <= s_writedata;
          default: ;
        endcase
      end
      // ---- cap nhat khi dang chay (dat sau CSR de uu tien, busy khi do chac chan = 1)
      if (tx_fire) begin
        tx_len <= tx_len - 32'd1;
        if (tx_len == 32'd1) begin
          tx_busy <= 1'b0;
          tx_done <= 1'b1;
        end
      end
      if (rx_fire) begin
        rx_len <= rx_len - 32'd1;
        if (rx_len == 32'd1) begin
          rx_busy <= 1'b0;
          rx_done <= 1'b1;
        end
      end
    end
  end

  // ---------------------------------------------------------------- doc (latency 1)
  wire [31:0] ctrl_rd   = {28'd0, rx_irq_en, tx_irq_en, 2'b00};
  wire [31:0] status_rd = {22'd0, rx_ded, rx_sec, rx_empty, rx_full, tx_empty, tx_full,
                           rx_done, tx_done, rx_busy, tx_busy};
  reg  [31:0] rd_reg;
  reg         rd_is_rxdata;               // RX_DATA: lay truc tiep tu out cua FIFO (cung tre 1 chu ky)

  always @(posedge clk or posedge reset) begin
    if (reset) begin
      rd_reg       <= 32'd0;
      rd_is_rxdata <= 1'b0;
    end
    else if (s_read) begin
      rd_is_rxdata <= (s_address == 3'd7);
      case (s_address)
        3'd0:    rd_reg <= ctrl_rd;
        3'd1:    rd_reg <= status_rd;
        3'd2:    rd_reg <= {16'd0, baud_div_r};
        3'd3:    rd_reg <= tx_len;
        3'd5:    rd_reg <= rx_len;
        default: rd_reg <= 32'd0;
      endcase
    end
  end
  assign s_readdata = rd_is_rxdata ? {24'd0, uart_receive_data} : rd_reg;

  // ---------------------------------------------------------------- ngat
  assign irq = (tx_done & tx_irq_en) | (rx_done & rx_irq_en);

  // ===========================================================================
  // ======================== ST (truoc day: uart_st) ==========================
  // ===========================================================================

  // ---------------------------------------------------------------- sink (TX)
  // tx_hold: sau moi byte day vao FIFO, ha ready 1 chu ky de tx_full kip cap nhat
  // (chua biet tx_full cua FIFO la combinational hay registered). Toc do toi da
  // 1 byte / 2 chu ky, van cao hon toc do UART rat nhieu. ready khong phu thuoc valid.
  reg tx_hold;
  assign st_tx_ready  = tx_en && !tx_full && !tx_hold;
  assign tx_fire      = st_tx_valid && st_tx_ready;
  assign st_send      = tx_fire;
  assign st_send_data = st_tx_data;

  always @(posedge clk or posedge reset) begin
    if (reset) tx_hold <= 1'b0;
    else       tx_hold <= tx_fire;
  end

  // ---------------------------------------------------------------- source (RX)
  // Dem 1 phan tu: pop FIFO (st_receive) -> sau 1 chu ky lay uart_receive_data
  // -> giu den khi st_rx_ready. Moi byte ~3 chu ky.
  reg       rx_pop_d, rx_vld_r, rx_first;
  reg [7:0] rx_dat_r;
  assign st_receive = rx_en && !rx_empty && !rx_vld_r && !rx_pop_d;
  assign rx_fire    = rx_vld_r && st_rx_ready;

  always @(posedge clk or posedge reset) begin
    if (reset) begin
      rx_pop_d <= 1'b0;
      rx_vld_r <= 1'b0;
      rx_dat_r <= 8'd0;
      rx_first <= 1'b1;
    end
    else begin
      rx_pop_d <= st_receive;
      if (rx_pop_d) begin
        rx_dat_r <= uart_receive_data;
        rx_vld_r <= 1'b1;
      end
      else if (rx_fire) rx_vld_r <= 1'b0;

      if (!rx_en)        rx_first <= 1'b1;
      else if (rx_fire)  rx_first <= 1'b0;
    end
  end

  assign st_rx_data  = rx_dat_r;
  assign st_rx_valid = rx_vld_r;
  assign st_rx_sop   = rx_first;
  assign st_rx_eop   = rx_last;
endmodule