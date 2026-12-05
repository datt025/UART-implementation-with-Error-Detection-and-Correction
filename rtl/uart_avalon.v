// UART (Hamming SEC-DED, oversampling 16x) + cau noi Avalon-ST cho IP DMA
// Reset: reset_n muc thap (dung chung chuan Avalon/Platform Designer)
//   - s_*     : Avalon-MM slave (CSR)
//   - st_tx_* : Avalon-ST sink   (IP DMA MM->ST -> UART TX)
//   - st_rx_* : Avalon-ST source (UART RX -> IP DMA ST->MM)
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

  wire        uart_send, uart_receive;
  wire [7:0]  uart_send_data, uart_receive_data;
  wire        tx_full, tx_empty, rx_full, rx_empty, rx_sec, rx_ded;
  wire [15:0] baud_div;

  uart_top u_uart (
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

  uart_dma #(.RESET_DIV(RESET_DIV)) u_dma (
    .clk(clk),
    .reset(reset),
    .s_address(s_address),
    .s_read(s_read),
    .s_write(s_write),
    .s_writedata(s_writedata),
    .s_readdata(s_readdata),
    .st_tx_data(st_tx_data),
    .st_tx_valid(st_tx_valid),
    .st_tx_ready(st_tx_ready),
    .st_rx_data(st_rx_data),
    .st_rx_valid(st_rx_valid),
    .st_rx_ready(st_rx_ready),
    .st_rx_sop(st_rx_sop),
    .st_rx_eop(st_rx_eop),
    .irq(irq),
    .uart_send(uart_send),
    .uart_send_data(uart_send_data),
    .uart_receive(uart_receive),
    .uart_receive_data(uart_receive_data),
    .tx_full(tx_full),
    .tx_empty(tx_empty),
    .rx_full(rx_full),
    .rx_empty(rx_empty),
    .rx_sec(rx_sec),
    .rx_ded(rx_ded),
    .baud_div(baud_div)
  );
endmodule
