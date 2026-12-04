// =============================================================================
// uart_dma - DMA 2 kenh cho UART, giao tiep Avalon-MM
//   - Avalon-MM slave  (CSR)    : 32 bit, dia chi theo word (s_address[2:0]),
//                                 ghi khong wait, doc co fixed readLatency = 1
//   - Avalon-MM master (bo nho) : 32 bit, dia chi theo BYTE, truyen 1 byte moi lan
//                                 (dung byteenable), doc dung readdatavalid
//   - Kenh TX: bo nho -> TX FIFO cua UART
//   - Kenh RX: RX FIFO cua UART -> bo nho
//
// Register map (word address):
//   0 CTRL    W: [0] TX_START (tu xoa), [1] RX_START (tu xoa)
//             RW:[2] TX_IRQ_EN, [3] RX_IRQ_EN, [10:8] BAUD_SEL
//   1 STATUS  R : [0] tx_busy [1] rx_busy [2] tx_done [3] rx_done
//                 [4] tx_full [5] tx_empty [6] rx_full [7] rx_empty
//                 [8] rx_sec  [9] rx_ded
//             W1C:[2] xoa tx_done, [3] xoa rx_done
//   2 TX_ADDR RW: dia chi byte nguon (tang dan khi dang chay)
//   3 TX_LEN  RW: so byte can gui    (giam dan khi dang chay)
//   4 RX_ADDR RW: dia chi byte dich  (tang dan khi dang chay)
//   5 RX_LEN  RW: so byte can nhan   (giam dan khi dang chay)
//   6 TX_DATA W : CPU day 1 byte vao TX FIFO (chi khi kenh TX khong chay)
//   7 RX_DATA R : CPU lay 1 byte tu RX FIFO  (chi khi kenh RX khong chay)
// Ghi TX_ADDR/TX_LEN/RX_ADDR/RX_LEN khi kenh tuong ung dang busy se bi bo qua.
// =============================================================================
module uart_dma (
  input clk, reset,                       // reset: muc cao, bat dong bo

  // Avalon-MM slave (CSR)
  input  [2:0]  s_address,
  input         s_read,
  input         s_write,
  input  [31:0] s_writedata,
  output [31:0] s_readdata,

  // Avalon-MM master (bo nho)
  output [31:0] m_address,                // dia chi byte
  output        m_read,
  output        m_write,
  output [31:0] m_writedata,
  output [3:0]  m_byteenable,
  input  [31:0] m_readdata,
  input         m_readdatavalid,
  input         m_waitrequest,

  output        irq,

  // phia UART
  output        uart_send,
  output [7:0]  uart_send_data,
  output        uart_receive,
  input  [7:0]  uart_receive_data,
  input         tx_full, tx_empty, rx_full, rx_empty,
  input         rx_sec, rx_ded,
  output [2:0]  baud_rate_sel
);
  // ---------------------------------------------------------------- thanh ghi
  reg        tx_busy, rx_busy, tx_done, rx_done;
  reg        tx_irq_en, rx_irq_en;
  reg [2:0]  baud_sel;
  reg [31:0] tx_addr, tx_len, rx_addr, rx_len;

  // ---------------------------------------------------------------- FSM master
  localparam IDLE = 3'd0, TX_RD = 3'd1, TX_RDWAIT = 3'd2, TX_PUSH = 3'd3,
             RX_POP = 3'd4, RX_WAIT = 3'd5, RX_WR = 3'd6;
  reg [2:0] state;
  reg [7:0] tx_byte, rx_byte;
  reg       prio_rx;                      // luan phien khi ca 2 kenh deu san sang

  wire tx_ready = tx_busy && !tx_full;
  wire rx_ready = rx_busy && !rx_empty;

  wire [7:0] rd_lane = m_readdata[tx_addr[1:0] * 8 +: 8];

  always @(posedge clk or posedge reset) begin
    if (reset) begin
      state   <= IDLE;
      tx_byte <= 8'd0;
      rx_byte <= 8'd0;
      prio_rx <= 1'b0;
    end
    else begin
      case (state)
        IDLE: begin
          if (tx_ready && (!rx_ready || !prio_rx)) state <= TX_RD;
          else if (rx_ready)                       state <= RX_POP;
        end
        TX_RD: begin                    // giu m_read/m_address cho den khi !waitrequest
          if (!m_waitrequest) begin
            prio_rx <= 1'b1;
            if (m_readdatavalid) begin
              tx_byte <= rd_lane;
              state   <= TX_PUSH;
            end
            else state <= TX_RDWAIT;
          end
        end
        TX_RDWAIT: begin
          if (m_readdatavalid) begin
            tx_byte <= rd_lane;
            state   <= TX_PUSH;
          end
        end
        TX_PUSH: state <= IDLE;         // uart_send = 1 trong trang thai nay
        RX_POP:  state <= RX_WAIT;      // uart_receive = 1 trong trang thai nay
        RX_WAIT: begin                  // data_buffer: out hop le sau 1 chu ky
          rx_byte <= uart_receive_data;
          state   <= RX_WR;
        end
        RX_WR: begin                    // giu m_write/m_address cho den khi !waitrequest
          if (!m_waitrequest) begin
            prio_rx <= 1'b0;
            state   <= IDLE;
          end
        end
        default: state <= IDLE;
      endcase
    end
  end

  wire tx_step = (state == TX_PUSH);
  wire rx_step = (state == RX_WR) && !m_waitrequest;

  assign m_read       = (state == TX_RD);
  assign m_write      = (state == RX_WR);
  assign m_address    = (state == RX_WR) ? rx_addr : tx_addr;
  assign m_writedata  = {4{rx_byte}};
  assign m_byteenable = 4'b0001 << m_address[1:0];

  // ---------------------------------------------------------------- CPU truc tiep
  wire cpu_send = s_write && (s_address == 3'd6) && !tx_busy;
  wire cpu_pop  = s_read  && (s_address == 3'd7) && !rx_busy;

  assign uart_send      = tx_step | cpu_send;
  assign uart_send_data = tx_step ? tx_byte : s_writedata[7:0];
  assign uart_receive   = (state == RX_POP) | cpu_pop;
  assign baud_rate_sel  = baud_sel;

  // ---------------------------------------------------------------- CSR ghi + dem
  always @(posedge clk or posedge reset) begin
    if (reset) begin
      tx_busy <= 1'b0;  rx_busy <= 1'b0;
      tx_done <= 1'b0;  rx_done <= 1'b0;
      tx_irq_en <= 1'b0; rx_irq_en <= 1'b0;
      baud_sel <= 3'b000;
      tx_addr <= 32'd0; tx_len <= 32'd0;
      rx_addr <= 32'd0; rx_len <= 32'd0;
    end
    else begin
      // ---- ghi CSR
      if (s_write) begin
        case (s_address)
          3'd0: begin
            tx_irq_en <= s_writedata[2];
            rx_irq_en <= s_writedata[3];
            baud_sel  <= s_writedata[10:8];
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
          3'd2: if (!tx_busy) tx_addr <= s_writedata;
          3'd3: if (!tx_busy) tx_len  <= s_writedata;
          3'd4: if (!rx_busy) rx_addr <= s_writedata;
          3'd5: if (!rx_busy) rx_len  <= s_writedata;
          default: ;
        endcase
      end
      // ---- cap nhat khi dang chay (dat sau CSR de uu tien, tx_busy/rx_busy khi do chac chan = 1)
      if (tx_step) begin
        tx_addr <= tx_addr + 32'd1;
        tx_len  <= tx_len - 32'd1;
        if (tx_len == 32'd1) begin
          tx_busy <= 1'b0;
          tx_done <= 1'b1;
        end
      end
      if (rx_step) begin
        rx_addr <= rx_addr + 32'd1;
        rx_len  <= rx_len - 32'd1;
        if (rx_len == 32'd1) begin
          rx_busy <= 1'b0;
          rx_done <= 1'b1;
        end
      end
    end
  end

  // ---------------------------------------------------------------- CSR doc (latency 1)
  wire [31:0] ctrl_rd   = {21'd0, baud_sel, 4'd0, rx_irq_en, tx_irq_en, 2'b00};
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
        3'd2:    rd_reg <= tx_addr;
        3'd3:    rd_reg <= tx_len;
        3'd4:    rd_reg <= rx_addr;
        3'd5:    rd_reg <= rx_len;
        default: rd_reg <= 32'd0;
      endcase
    end
  end
  assign s_readdata = rd_is_rxdata ? {24'd0, uart_receive_data} : rd_reg;

  // ---------------------------------------------------------------- ngat
  assign irq = (tx_done & tx_irq_en) | (rx_done & rx_irq_en);
endmodule
