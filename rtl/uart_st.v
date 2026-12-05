// =============================================================================
// uart_st - cau noi Avalon-ST <-> FIFO cua UART
//   - Avalon-ST sink   (TX): 8 bit, readyLatency = 0   (IP DMA MM->ST -> UART)
//   - Avalon-ST source (RX): 8 bit, readyLatency = 0, co sop/eop (UART -> IP DMA ST->MM)
//   Khong giu thanh ghi cau hinh: kenh chi chay khi tx_en / rx_en = 1 (tu uart_csr).
//   tx_fire / rx_fire: xung 1 chu ky moi khi 1 byte di qua, uart_csr dung de dem len.
// =============================================================================
module uart_st (
  input clk, reset,                       // reset: muc cao, bat dong bo

  // dieu khien tu uart_csr
  input         tx_en,
  input         rx_en,
  input         rx_last,                  // byte dang giao la byte cuoi -> st_rx_eop
  output        tx_fire,
  output        rx_fire,

  // Avalon-ST sink (TX)
  input  [7:0]  st_tx_data,
  input         st_tx_valid,
  output        st_tx_ready,

  // Avalon-ST source (RX)
  output [7:0]  st_rx_data,
  output        st_rx_valid,
  input         st_rx_ready,
  output        st_rx_sop,
  output        st_rx_eop,

  // phia FIFO cua UART
  output        uart_send,                // = tx_fire
  output [7:0]  uart_send_data,
  output        uart_receive,             // xung pop RX FIFO
  input  [7:0]  uart_receive_data,
  input         tx_full,
  input         rx_empty
);
  // ---------------------------------------------------------------- sink (TX)
  // tx_hold: sau moi byte day vao FIFO, ha ready 1 chu ky de tx_full kip cap nhat
  // (chua biet tx_full cua FIFO la combinational hay registered). Toc do toi da
  // 1 byte / 2 chu ky, van cao hon toc do UART rat nhieu. ready khong phu thuoc valid.
  reg tx_hold;
  assign st_tx_ready    = tx_en && !tx_full && !tx_hold;
  assign tx_fire        = st_tx_valid && st_tx_ready;
  assign uart_send      = tx_fire;
  assign uart_send_data = st_tx_data;

  always @(posedge clk or posedge reset) begin
    if (reset) tx_hold <= 1'b0;
    else       tx_hold <= tx_fire;
  end

  // ---------------------------------------------------------------- source (RX)
  // Dem 1 phan tu: pop FIFO (uart_receive) -> sau 1 chu ky lay uart_receive_data
  // -> giu den khi st_rx_ready. Moi byte ~3 chu ky.
  reg       rx_pop_d, rx_vld_r, rx_first;
  reg [7:0] rx_dat_r;
  assign uart_receive = rx_en && !rx_empty && !rx_vld_r && !rx_pop_d;
  assign rx_fire      = rx_vld_r && st_rx_ready;

  always @(posedge clk or posedge reset) begin
    if (reset) begin
      rx_pop_d <= 1'b0;
      rx_vld_r <= 1'b0;
      rx_dat_r <= 8'd0;
      rx_first <= 1'b1;
    end
    else begin
      rx_pop_d <= uart_receive;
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
