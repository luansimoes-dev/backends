using Shogi.Benchmark.V1;
using Shogi.Orleans;
using Xunit;
using ProtoPieceType = Shogi.Benchmark.V1.PieceType;
using ProtoSide = Shogi.Benchmark.V1.Side;

namespace Shogi.Orleans.Tests;

public sealed class EngineTests
{
    [Fact]
    public void InitialBoardMatchesTheNineByNinePosition()
    {
        var board = ShogiBoard.Initial();

        Assert.Equal(40, board.Squares.Count);
        Assert.Equal(new Piece(PieceType.King, Side.Sente), board.Get(new Position(8, 4)));
        Assert.Equal(new Piece(PieceType.Rook, Side.Gote), board.Get(new Position(1, 1)));
        Assert.Empty(board.Hands[Side.Sente]);
        Assert.Empty(board.Hands[Side.Gote]);
    }

    [Fact]
    public void PawnMovesOneSquareAndCannotMoveTwo()
    {
        var board = ShogiBoard.Initial();

        Assert.True(Rules.ValidMove(board, new Position(6, 4), new Position(5, 4), Side.Sente, false));
        Assert.False(Rules.ValidMove(board, new Position(6, 4), new Position(4, 4), Side.Sente, false));
    }

    [Fact]
    public void MandatoryPawnPromotionIsAppliedAutomatically()
    {
        var board = BoardWith(
            (0, 8, ProtoPieceType.King, ProtoSide.Gote),
            (1, 4, ProtoPieceType.Pawn, ProtoSide.Sente),
            (8, 8, ProtoPieceType.King, ProtoSide.Sente));
        var from = new Position(1, 4);
        var to = new Position(0, 4);

        Assert.True(Rules.ValidMove(board, from, to, Side.Sente, false));
        var moved = board.Move(from, to, false, out var captured);

        Assert.Null(captured);
        Assert.Equal(new Piece(PieceType.PromotedPawn, Side.Sente), moved.Get(to));
    }

    [Fact]
    public void PawnDropRejectsNifu()
    {
        var board = BoardWith(
            (0, 8, ProtoPieceType.King, ProtoSide.Gote),
            (4, 3, ProtoPieceType.Pawn, ProtoSide.Sente),
            (8, 8, ProtoPieceType.King, ProtoSide.Sente),
            senteHand: [ProtoPieceType.Pawn]);

        Assert.False(Rules.ValidDrop(board, PieceType.Pawn, new Position(5, 3), Side.Sente));
        Assert.True(Rules.ValidDrop(board, PieceType.Pawn, new Position(5, 4), Side.Sente));
    }

    [Fact]
    public void FixturePositionDetectsCheckmateAfterTheRookMove()
    {
        var board = BoardWith(
            (0, 0, ProtoPieceType.King, ProtoSide.Gote),
            (1, 2, ProtoPieceType.Gold, ProtoSide.Sente),
            (2, 1, ProtoPieceType.Rook, ProtoSide.Sente),
            (8, 8, ProtoPieceType.King, ProtoSide.Sente));
        var moved = board.Move(new Position(2, 1), new Position(2, 0), false, out _);

        Assert.True(Rules.Checkmate(moved, Side.Gote));
    }

    private static ShogiBoard BoardWith(
        (uint Row, uint Col, ProtoPieceType Type, ProtoSide Owner) piece1,
        (uint Row, uint Col, ProtoPieceType Type, ProtoSide Owner) piece2,
        (uint Row, uint Col, ProtoPieceType Type, ProtoSide Owner) piece3,
        (uint Row, uint Col, ProtoPieceType Type, ProtoSide Owner)? piece4 = null,
        ProtoPieceType[]? senteHand = null)
    {
        var board = new Shogi.Benchmark.V1.Board();
        Add(piece1);
        Add(piece2);
        Add(piece3);
        if (piece4.HasValue) Add(piece4.Value);
        board.Hands.Add(new Hand
        {
            Owner = ProtoSide.Sente,
            Pieces = { senteHand ?? [] }
        });
        board.Hands.Add(new Hand { Owner = ProtoSide.Gote });
        return ShogiBoard.FromProto(board);

        void Add((uint Row, uint Col, ProtoPieceType Type, ProtoSide Owner) piece) =>
            board.Squares.Add(new Square
            {
                Position = new Shogi.Benchmark.V1.Position { Row = piece.Row, Col = piece.Col },
                Piece = new Shogi.Benchmark.V1.Piece { Type = piece.Type, Owner = piece.Owner }
            });
    }
}
