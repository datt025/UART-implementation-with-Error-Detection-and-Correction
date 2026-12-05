// =============================================================================
// uart_csr - thanh ghi dieu khien cho UART (Avalon-MM slave, 32 bit)
//   Khong chua luong du lieu stream (xem uart_st). Giao tiep voi uart_st qua
//   tx_en / rx_en / rx_last / tx_fire / rx_fire.
//   Doc: fixed readLatency = 1, ghi khong wait. Dia chi theo word.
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
// =============================================================================
module uart_csr #(
  parameter [15:0] RESET_DIV = 16'd27     // gia tri baud_div sau reset (50 MHz, 115200)
) (
  input clk, reset,                       // reset: muc cao, bat dong bo

  // Avalon-MM slave (CSR)
  input  [2:0]  s_address,
  input         s_read,
  input         s_write,
  input  [31:0] s_writedata,
  output [31:0] s_readdata,

  output        irq,

  // sang/tu uart_st
  output        tx_en,                    // kenh TX dang chay (busy)
  output        rx_en,                    // kenh RX dang chay (busy)
  output        rx_last,                  // byte RX sap giao la byte cuoi (rx_len == 1)
  input         tx_fire,                  // 1 byte da di qua kenh TX
  input         rx_fire,                  // 1 byte da di qua kenh RX

  // CPU truc tiep (TX_DATA / RX_DATA)
  output        cpu_send,
  output [7:0]  cpu_send_data,
  output        cpu_pop,

  // phia UART
  input  [7:0]  uart_receive_data,
  input         tx_full, tx_empty, rx_full, rx_empty,
  input         rx_sec, rx_ded,
  output [15:0] baud_div
);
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
endmodule
