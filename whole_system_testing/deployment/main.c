
#include "xaxidma.h"
#include "xparameters.h"
#include "xil_printf.h"
#include "xil_cache.h"

// PARAMETERS
#define DMA_DEV_ID          XPAR_AXIDMA_0_DEVICE_ID
#define MEM_BASE_ADDR       0x01000000
#define TX_BUFFER_BASE      (MEM_BASE_ADDR + 0x00100000)
#define RX_BUFFER_BASE      (MEM_BASE_ADDR + 0x00200000)
#define N                   128
#define PPC                 2
// Each pixel is 16-bit (2 bytes). BUT Stream Data Width is 32-bit (PPC=2).
// Total Bytes = N * N * 2 (bytes/pixel) = 32 KB.
#define IMAGE_SIZE_BYTES    (N * N * 2)

XAxiDma AxiDma;

int init_dma() {
    XAxiDma_Config *CfgPtr;
    int Status;

    CfgPtr = XAxiDma_LookupConfig(DMA_DEV_ID);
    if (!CfgPtr) {
        xil_printf("No config found for %d\r\n", DMA_DEV_ID);
        return XST_FAILURE;
    }

    Status = XAxiDma_CfgInitialize(&AxiDma, CfgPtr);
    if (Status != XST_SUCCESS) {
        xil_printf("Initialization failed %d\r\n", Status);
        return XST_FAILURE;
    }

    if (XAxiDma_HasSg(&AxiDma)) {
        xil_printf("Device configured as SG mode \r\n");
        return XST_FAILURE;
    }

    XAxiDma_IntrDisable(&AxiDma, XAXIDMA_IRQ_ALL_MASK, XAXIDMA_DEVICE_TO_DMA);
    XAxiDma_IntrDisable(&AxiDma, XAXIDMA_IRQ_ALL_MASK, XAXIDMA_DMA_TO_DEVICE);

    return XST_SUCCESS;
}

int main() {
    int Status;
    u8 *TxBufferPtr = (u8 *)TX_BUFFER_BASE;
    u8 *RxBufferPtr = (u8 *)RX_BUFFER_BASE;

    xil_printf("\r\n--- FPGA Phase Unwrap Test ---\r\n");

    Status = init_dma();
    if (Status != XST_SUCCESS) {
        xil_printf("DMA Init Failed\r\n");
        return XST_FAILURE;
    }
    
    // Clear RX Buffer
    memset(RxBufferPtr, 0, IMAGE_SIZE_BYTES);

    xil_printf("Waiting for Input Image (Send binary via UART)...\r\n");
    
    // Simple UART Receive Loop (Note: This is slow/blocking. 
    // For large images, consider XSdwPs_PolledTransfer if SD card available, 
    // or just assume debugger writes memory).
    // For demo, we assume the USER loads 'input_case.bin' to TX_BUFFER_BASE 
    // via XSCT (Xilinx debugger) or a simple script.
    
    // Mock Gen (Plane Pattern) if no input
    u16 *ptr16 = (u16 *)TX_BUFFER_BASE;
    for(int i=0; i<N*N; i++) {
        // ptr16[i] = (i % 256) << 4; // Dummy pattern
    }
    
    Xil_DCacheFlushRange((UINTPTR)TxBufferPtr, IMAGE_SIZE_BYTES);
    Xil_DCacheFlushRange((UINTPTR)RxBufferPtr, IMAGE_SIZE_BYTES);

    xil_printf("Starting DMA Transfer...\r\n");

    // 1. Kick off S2MM (Receive from FPGA)
    Status = XAxiDma_SimpleTransfer(&AxiDma,(UINTPTR) RxBufferPtr,
            IMAGE_SIZE_BYTES, XAXIDMA_DEVICE_TO_DMA);
    if (Status != XST_SUCCESS) return XST_FAILURE;

    // 2. Kick off MM2S (Send to FPGA)
    Status = XAxiDma_SimpleTransfer(&AxiDma,(UINTPTR) TxBufferPtr,
            IMAGE_SIZE_BYTES, XAXIDMA_DMA_TO_DEVICE);
    if (Status != XST_SUCCESS) return XST_FAILURE;

    // 3. Poll for completion
    while (XAxiDma_Busy(&AxiDma,XAXIDMA_DMA_TO_DEVICE) || 
           XAxiDma_Busy(&AxiDma,XAXIDMA_DEVICE_TO_DMA)) {
            /* Wait */
    }

    xil_printf("DMA Done.\r\n");
    
    // Invalidate Cache to read fresh data
    Xil_DCacheInvalidateRange((UINTPTR)RxBufferPtr, IMAGE_SIZE_BYTES);

    // Verify / Print Output check
    u16 *rx16 = (u16 *)RxBufferPtr;
    xil_printf("Result Sample (First 8 pixels):\r\n");
    for(int i=0; i<8; i++) {
        xil_printf("0x%04X ", rx16[i]);
    }
    xil_printf("\r\n");
    
    // Optional: Dump whole image over UART for PC script to capture?
    // write(rx16, IMAGE_SIZE_BYTES);

    return XST_SUCCESS;
}
