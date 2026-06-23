import torch
import torch.nn as nn

class KeyboardBioNet(nn.Module):
    def __init__(self, input_dim=60, hidden_dim=128, embed_dim=64):
        super(KeyboardBioNet, self).__init__()
        
        # 1D Convolution to extract local motif features (e.g., digraphs, trigraphs)
        # Input shape: (Batch, Channels, SeqLen) - but our input is just a flattened vector of 60.
        # The 60 features are 20 Dwell, 20 Flight, 20 DEFT.
        # We reshape it to (Batch, 3, 20) inside the network.
        self.conv1 = nn.Conv1d(in_channels=3, out_channels=32, kernel_size=3, padding=1)
        self.relu = nn.ReLU()
        self.conv2 = nn.Conv1d(in_channels=32, out_channels=64, kernel_size=3, padding=1)
        
        # Bi-LSTM to capture long range cadence
        self.lstm = nn.LSTM(input_size=64, hidden_size=hidden_dim, 
                            num_layers=2, batch_first=True, bidirectional=True)
        
        # Attention layer (simplified self-attention)
        self.attention = nn.Linear(hidden_dim * 2, 1)
        
        # Siamese embedding dense layers
        self.fc1 = nn.Linear(hidden_dim * 2, 128)
        self.fc2 = nn.Linear(128, embed_dim)
        
    def forward(self, x):
        # x shape: (Batch, 60)
        # Reshape to (Batch, Channels=3, SeqLen=20)
        batch_size = x.size(0)
        x = x.view(batch_size, 3, 20)
        
        # CNN
        x = self.relu(self.conv1(x))
        x = self.relu(self.conv2(x)) # Shape: (Batch, 64, 20)
        
        # LSTM expects (Batch, SeqLen, Features)
        x = x.permute(0, 2, 1) # Shape: (Batch, 20, 64)
        
        lstm_out, _ = self.lstm(x) # Shape: (Batch, 20, hidden_dim*2)
        
        # Attention
        attn_weights = torch.softmax(self.attention(lstm_out), dim=1)
        context_vector = torch.sum(attn_weights * lstm_out, dim=1) # Shape: (Batch, hidden_dim*2)
        
        # Dense embeddings
        out = self.relu(self.fc1(context_vector))
        embed = self.fc2(out) # Shape: (Batch, embed_dim)
        
        # L2 normalize embeddings for triplet loss cosine/L2 space
        embed = nn.functional.normalize(embed, p=2, dim=1)
        
        return embed
