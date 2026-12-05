// UART (Hamming SEC-DED, oversampling 16x) + Avalon-MM CSR + Avalon-ST cho IP DMA
// Reset: reset_n muc thap (dung chung chuan Avalon/Platform Designer)
//   - s_*     : Avalon-MM slave (CSR)           -> uart_csr
//   - st_tx_* : Avalon-ST sink   (MM->ST -> UART TX) -> uart_st
//   - st_rx_* : Avalon-ST source (UART RX -> ST->MM) -> uart_st
module uart_avalon #(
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

  // ---- uart_csr <-> uart_st
  wire        tx_en, rx_en, rx_last, tx_fire, rx_fire;

  // ---- 2 nguon day/lay byte: stream (uart_st) va CPU truc tiep (uart_csr)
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

  uart_csr #(.RESET_DIV(RESET_DIV)) u_csr (
    .clk(clk),
    .reset(reset),
    .s_address(s_address),
    .s_read(s_read),
    .s_write(s_write),
    .s_writedata(s_writedata),
    .s_readdata(s_readdata),
    .irq(irq),
    .tx_en(tx_en),
    .rx_en(rx_en),
    .rx_last(rx_last),
    .tx_fire(tx_fire),
    .rx_fire(rx_fire),
    .cpu_send(cpu_send),
    .cpu_send_data(cpu_send_data),
    .cpu_pop(cpu_pop),
    .uart_receive_data(uart_receive_data),
    .tx_full(tx_full),
    .tx_empty(tx_empty),
    .rx_full(rx_full),
    .rx_empty(rx_empty),
    .rx_sec(rx_sec),
    .rx_ded(rx_ded),
    .baud_div(baud_div)
  );

  uart_st u_st (
    .clk(clk),
    .reset(reset),
    .tx_en(tx_en),
    .rx_en(rx_en),
    .rx_last(rx_last),
    .tx_fire(tx_fire),
    .rx_fire(rx_fire),
    .st_tx_data(st_tx_data),
    .st_tx_valid(st_tx_valid),
    .st_tx_ready(st_tx_ready),
    .st_rx_data(st_rx_data),
    .st_rx_valid(st_rx_valid),
    .st_rx_ready(st_rx_ready),
    .st_rx_sop(st_rx_sop),
    .st_rx_eop(st_rx_eop),
    .uart_send(st_send),
    .uart_send_data(st_send_data),
    .uart_receive(st_receive),
    .uart_receive_data(uart_receive_data),
    .tx_full(tx_full),
    .rx_empty(rx_empty)
  );
endmodule
